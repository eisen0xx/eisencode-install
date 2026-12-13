#!/bin/bash
# Runs ON THE BOX: install eisencode 2.4.20 from the draft release asset.
# Draft releases are only reachable with a token; pass it as $1.
#   bash box-install-2420.sh <github-token>
set -uo pipefail
TOK="${1:?usage: box-install-2420.sh <github-token>}"
API=https://api.github.com/repos/eisen0xx/eisencode-install/releases/480096272/assets
ASSET=cli-linux-x64-baseline.tar.gz   # glibc, runs on any x64 linux

cd /tmp && rm -rf eisen2420 && mkdir eisen2420 && cd eisen2420
AID=$(curl -s -H "Authorization: token $TOK" "$API" | python3 -c "import json,sys; ids=[a['id'] for a in json.load(sys.stdin) if a['name']=='$ASSET']; print(ids[0] if ids else '')")
[ -n "$AID" ] || { echo "ASSET_NOT_FOUND $ASSET"; exit 1; }
curl -sL -H "Authorization: token $TOK" -H "Accept: application/octet-stream" -o cli.tgz "https://api.github.com/repos/eisen0xx/eisencode-install/releases/assets/$AID"
tar xzf cli.tgz
install -m755 eisencode ~/.local/bin/eisencode
~/.local/bin/eisencode --version
