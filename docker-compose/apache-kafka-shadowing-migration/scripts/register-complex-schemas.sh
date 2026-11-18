#!/bin/bash
# Register more advanced Schema Registry content on the source Karapace
# registry, to verify that shadow_schema_registry_api replicates more than
# simple standalone Avro schemas:
#   - A schema reference (one Avro schema referencing another)
#   - A FULL_TRANSITIVE compatibility override
#   - A JSON Schema subject
#   - A Protobuf subject
set -e

SR_URL="${SR_URL:-http://localhost:8081}"
CT="Content-Type: application/vnd.schemaregistry.v1+json"

echo "Registering base Avro schema 'address-value' (reference target)..."
curl -s -X POST "${SR_URL}/subjects/address-value/versions" -H "$CT" \
  -d '{
    "schema": "{\"type\":\"record\",\"name\":\"Address\",\"namespace\":\"com.redpanda.demo\",\"fields\":[{\"name\":\"street\",\"type\":\"string\"},{\"name\":\"city\",\"type\":\"string\"},{\"name\":\"postal_code\",\"type\":\"string\"}]}"
  }'
echo

echo "Registering 'shipping-value' (Avro), which references 'address-value'..."
curl -s -X POST "${SR_URL}/subjects/shipping-value/versions" -H "$CT" \
  -d '{
    "schema": "{\"type\":\"record\",\"name\":\"Shipping\",\"namespace\":\"com.redpanda.demo\",\"fields\":[{\"name\":\"order_id\",\"type\":\"string\"},{\"name\":\"destination\",\"type\":\"com.redpanda.demo.Address\"}]}",
    "references": [
      {"name": "com.redpanda.demo.Address", "subject": "address-value", "version": 1}
    ]
  }'
echo

echo "Setting FULL_TRANSITIVE compatibility on 'shipping-value'..."
curl -s -X PUT "${SR_URL}/config/shipping-value" -H "$CT" \
  -d '{"compatibility": "FULL_TRANSITIVE"}'
echo

echo "Registering 'warehouse-events-value' (JSON Schema)..."
curl -s -X POST "${SR_URL}/subjects/warehouse-events-value/versions" -H "$CT" \
  -d '{
    "schemaType": "JSON",
    "schema": "{\"$schema\":\"http://json-schema.org/draft-07/schema#\",\"title\":\"WarehouseEvent\",\"type\":\"object\",\"properties\":{\"sku\":{\"type\":\"string\"},\"quantity\":{\"type\":\"integer\"}},\"required\":[\"sku\",\"quantity\"]}"
  }'
echo

echo "Registering 'inventory-events-value' (Protobuf)..."
curl -s -X POST "${SR_URL}/subjects/inventory-events-value/versions" -H "$CT" \
  -d '{
    "schemaType": "PROTOBUF",
    "schema": "syntax = \"proto3\";\npackage com.redpanda.demo;\nmessage InventoryEvent {\n  string sku = 1;\n  int32 quantity = 2;\n}\n"
  }'
echo

echo
echo "Subjects on the source registry:"
curl -s "${SR_URL}/subjects"
echo
echo
echo "Subjects that reference 'address-value' version 1:"
curl -s "${SR_URL}/subjects/address-value/versions/1/referencedby"
echo
