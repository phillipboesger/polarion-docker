"""Download the newest Polarion installer of one version from the private Google Drive folder.

Environment: GOOGLE_SERVICE_ACCOUNT_KEY, GOOGLE_DRIVE_FOLDER_ID, VERSION (four digits, e.g. 2512).
Accepts Siemens' own names (PolarionALM_2606.2611_linux.zip, PolarionALM_2606_linux.zip) and the
short form PolarionALM_2606.zip. The highest monthly patch wins, then the newest upload.
"""

import hashlib
import json
import os
import re
import sys

INSTALLER = re.compile(r"PolarionALM_(\d{4})(?:\.(\d{4}))?(?:_linux)?\.zip")


def pick_installer(files: list, version: str):
    """Return (file, patch) for the newest installer of `version`, or None. patch may be ''."""
    found = []
    for entry in files:
        match = INSTALLER.fullmatch(entry["name"])
        if match and match.group(1) == version:
            patch = match.group(2) or ""
            found.append((int(patch or 0), entry.get("createdTime", ""), patch, entry))
    if not found:
        return None
    best = max(found, key=lambda item: item[:2])
    return best[3], best[2]


def _build_service(sa_key: str):
    # Imported here so the selection logic can be tested without the Google libraries.
    from google.oauth2 import service_account
    from googleapiclient.discovery import build

    creds = service_account.Credentials.from_service_account_info(
        json.loads(sa_key), scopes=["https://www.googleapis.com/auth/drive.readonly"]
    )
    return build("drive", "v3", credentials=creds)


def _download(service, file_id: str, target: str) -> str:
    """Stream the file to disk and return its SHA-256."""
    from googleapiclient.http import MediaIoBaseDownload

    with open(target, "wb") as out:
        downloader = MediaIoBaseDownload(
            out, service.files().get_media(fileId=file_id), chunksize=64 * 1024 * 1024
        )
        done = False
        while not done:
            status, done = downloader.next_chunk(num_retries=5)
            if status:
                print(f"Download {int(status.progress() * 100)}%.")

    digest = hashlib.sha256()
    with open(target, "rb") as saved:
        for block in iter(lambda: saved.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> None:
    version = os.environ["VERSION"]
    if not re.fullmatch(r"\d{4}", version):
        sys.exit(f"VERSION must be four digits, got {version!r}")

    service = _build_service(os.environ["GOOGLE_SERVICE_ACCOUNT_KEY"])
    folder_id = os.environ["GOOGLE_DRIVE_FOLDER_ID"]
    listing = (
        service.files()
        .list(
            q=f"'{folder_id}' in parents and name contains 'PolarionALM_{version}' and trashed = false",
            fields="files(id,name,createdTime,sha256Checksum)",
            pageSize=1000,
        )
        .execute()
    )
    picked = pick_installer(listing.get("files", []), version)
    if picked is None:
        sys.exit(f"No installer for Polarion {version} in the Drive folder")
    entry, patch = picked

    sha256 = _download(service, entry["id"], "data/polarion-linux.zip")
    if sha256 != entry.get("sha256Checksum"):
        sys.exit(f"{entry['name']}: SHA-256 {sha256}, Drive says {entry.get('sha256Checksum')}")
    print(f"Downloaded {entry['name']} (SHA-256 {sha256}) to data/polarion-linux.zip")

    # Used for the image labels and the patch tag. Every value matched a strict pattern above.
    github_output = os.environ.get("GITHUB_OUTPUT")
    if github_output:
        with open(github_output, "a", encoding="utf-8") as out:
            out.write(f"zip_name={entry['name']}\npatch={patch}\nsha256={sha256}\n")


if __name__ == "__main__":
    main()
