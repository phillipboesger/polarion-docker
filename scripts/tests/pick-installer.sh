#!/usr/bin/env bash
# Tests which installer scripts/download_polarion_zip.py picks from a Drive listing (no network).
set -euo pipefail
cd "$(dirname "$0")/.."
PYTHONDONTWRITEBYTECODE=1 python3 - <<'PY'
import sys
sys.path.insert(0, ".")
from download_polarion_zip import pick_installer

def pick(names, version="2606"):
    files = [{"id": str(i), "name": n, "createdTime": f"2026-01-{i + 1:02d}"} for i, n in enumerate(names)]
    got = pick_installer(files, version)
    return got and (got[0]["name"], got[1], got[0]["id"])

cases = [
    (["PolarionALM_2606.2611_linux.zip", "PolarionALM_2606.2609_linux.zip", "PolarionALM_2606.zip"],
     ("PolarionALM_2606.2611_linux.zip", "2611", "0")),
    (["PolarionALM_2606.zip", "PolarionALM_2606_linux.zip"], ("PolarionALM_2606_linux.zip", "", "1")),
    (["PolarionALM_2606.2611_linux.zip"] * 2, ("PolarionALM_2606.2611_linux.zip", "2611", "1")),
    (["incoming_PolarionALM_2606.2611_linux.zip", "PolarionUpdate_2606.zip", "PolarionALM_2606.2611_windows.zip",
      "PolarionALM_2606.2611_linux.zip.sha256", "PolarionALM_2606.zip\nx=1", "PolarionALM_2612.2606_linux.zip"], None),
]
for names, want in cases:
    got = pick(names)
    assert got == want, f"{names}: expected {want}, got {got}"
print(f"OK: {len(cases)} listings, highest patch wins and foreign files are ignored")
PY
