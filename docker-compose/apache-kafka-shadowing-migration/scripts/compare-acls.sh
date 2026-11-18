#!/bin/bash
# List ACLs on both sides of the shadow link.
set -euo pipefail

echo "=== Source (kafka-source) ==="
docker exec kafka-source /opt/kafka/bin/kafka-acls.sh --bootstrap-server 127.0.0.1:9095 --list
echo
echo "=== Destination (redpanda-shadow) ==="
docker exec redpanda-shadow rpk security acl list
