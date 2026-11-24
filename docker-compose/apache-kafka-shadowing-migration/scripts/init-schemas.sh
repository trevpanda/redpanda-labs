#!/bin/sh
# Entry point for the one-shot `schema-init` service: installs what
# create-schemas.sh needs in the alpine image, then runs it against Karapace.
set -eu
apk add --no-cache bash curl jq >/dev/null 2>&1
exec bash /scripts/create-schemas.sh
