#!/bin/sh
# Start Karapace's Schema Registry with SASL credentials taken from
# secrets/scram-credentials.env (loaded via env_file).
#
# Karapace reads every config key from a KARAPACE_-prefixed env var. It uses
# sasl_plain_username / sasl_plain_password for SCRAM mechanisms as well as
# PLAIN, so the SCRAM user maps straight onto those two keys.
set -eu

: "${SCRAM_USERNAME:?SCRAM_USERNAME not set -- check secrets/scram-credentials.env}"
: "${SCRAM_PASSWORD:?SCRAM_PASSWORD not set -- check secrets/scram-credentials.env}"

export KARAPACE_SASL_PLAIN_USERNAME="$SCRAM_USERNAME"
export KARAPACE_SASL_PLAIN_PASSWORD="$SCRAM_PASSWORD"

# Newer Karapace releases ship the registry as its own `schema_registry`
# module; older ones start it through `karapace` with
# KARAPACE_KARAPACE_REGISTRY=true. Use whichever this image has, so
# overriding KARAPACE_VERSION doesn't require editing this script.
if python3 -c "import importlib.util, sys; sys.exit(0 if importlib.util.find_spec('schema_registry') else 1)" 2>/dev/null; then
  echo "Starting Karapace Schema Registry (python3 -m schema_registry)..."
  exec python3 -m schema_registry
else
  echo "Starting Karapace Schema Registry (python3 -m karapace)..."
  exec python3 -m karapace
fi
