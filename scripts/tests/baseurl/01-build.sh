#!/usr/bin/env bash
# Build isolated Apache test image.
# Run from the repository root; CI calls it from .github/workflows/pr-checks.yml.
set -e

# Real config/baseurl.lua + config/polarion-baseurl.conf in a stock Apache that serves
# mock /polarion/ files (no licensed Polarion ZIP needed).
mkdir -p /tmp/baseurl-ctx
cp config/baseurl.lua config/polarion-baseurl.conf /tmp/baseurl-ctx/
cat > /tmp/baseurl-ctx/setup.sh <<'EOF'
#!/bin/bash
set -e
mkdir -p /var/www/mock
printf '{"links":{"self":"http://localhost/polarion/rest/v1/x","other":"http://localhost:9/keep"}}' > /var/www/mock/x.json
printf '<a href="http://localhost/polarion/a">a</a>' > /var/www/mock/x.html
printf 'var u="http://localhost/polarion/a";' > /var/www/mock/x.js
for _ in $(seq 1 30000); do printf '{"u":"http://localhost/polarion/a"}\n'; done > /var/www/mock/big.json
printf '{"u":"http://localhost/polarion/a"}' | gzip > /var/www/mock/z.json.gz
printf '{"u":"http://localhost/polarion/a","t":"http://loc' > /var/www/mock/tail.json
# GWT-RPC answers also carry the BARE string value "http://localhost" (no trailing
# slash), which the browser client appends paths to — Polarion Apps lose the port.
printf '["a","http://localhost","http://localhost:3000","http://localhost.example"]' > /var/www/mock/q.json
for _ in $(seq 1 30000); do printf '{"u":"http://localhost","n":1}\n'; done > /var/www/mock/qbig.json
printf 'x="http://localhost"' > /var/www/mock/qtail.json
printf '{"t":"http://loc' > /var/www/mock/qpart.json
printf 'AddType application/json .json\nAddEncoding gzip .gz\n<Location ~ \"/(polarion(?!(/bir)))\">\nSetOutputFilter DEFLATE\n</Location>\nAlias /polarion /var/www/mock\n<Directory /var/www/mock>\nRequire all granted\n</Directory>\n' > /etc/apache2/conf-available/mock.conf
a2enmod lua headers deflate >/dev/null
a2enconf zz-polarion-baseurl mock >/dev/null
echo 'ServerName localhost' >> /etc/apache2/apache2.conf
# Without this Apache mmaps each mock into ONE bucket and chunk-boundary cases never run.
echo 'EnableMMAP Off' >> /etc/apache2/apache2.conf
EOF
cat > /tmp/baseurl-ctx/Dockerfile <<'EOF'
FROM ubuntu:24.04
RUN apt-get -y update && apt-get -y install --no-install-recommends apache2 gzip && apt-get clean
COPY baseurl.lua /etc/apache2/lua/baseurl.lua
COPY polarion-baseurl.conf /etc/apache2/conf-available/zz-polarion-baseurl.conf
COPY setup.sh /setup.sh
RUN bash /setup.sh
CMD ["apache2ctl", "-D", "FOREGROUND"]
EOF
docker build -q -t baseurl-test:ci /tmp/baseurl-ctx
echo "✅ Apache base URL test image built"
