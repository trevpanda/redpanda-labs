#!/bin/bash
# Show the committed offsets for a consumer group on both sides of the
# shadow link. Because Shadowing preserves offsets, the committed offset
# for each partition should be identical on both clusters.
set -euo pipefail

GROUP="${1:-orders-app}"

echo "=== Source (kafka-source): group '${GROUP}' ==="
docker exec kafka-source /opt/kafka/bin/kafka-consumer-groups.sh \
  --bootstrap-server 127.0.0.1:9095 --describe --group "$GROUP"
echo
echo "=== Destination (redpanda-shadow): group '${GROUP}' ==="
docker exec redpanda-shadow rpk group describe "$GROUP"
