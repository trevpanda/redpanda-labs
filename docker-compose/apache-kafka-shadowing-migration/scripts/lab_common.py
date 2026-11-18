"""
Shared helpers for produce_topic_data.py, consume_topic_data.py, and
verify_replication.py.

Every script targets the SOURCE (Apache Kafka + Karapace) by default.
Point them at the DESTINATION by overriding:

  BOOTSTRAP_SERVERS=redpanda-shadow:9092
  SR_URL=http://redpanda-shadow:8081
"""
import json
import os

import fastavro
import requests

SOURCE_KAFKA_HOST = "kafka-source"

SR_URL = os.environ.get("SR_URL", "http://karapace:8081")
BOOTSTRAP_SERVERS = os.environ.get("BOOTSTRAP_SERVERS", f"{SOURCE_KAFKA_HOST}:29092")


def kafka_security_config(bootstrap_servers=BOOTSTRAP_SERVERS):
    """kafka-source requires TLS + SASL/SCRAM-SHA-256 (see docker-compose.yml).
    redpanda-shadow's Kafka API is plaintext and unauthenticated in this lab,
    so no security settings are returned for it."""
    if SOURCE_KAFKA_HOST not in bootstrap_servers:
        return {}
    return {
        "security.protocol": "SASL_SSL",
        "sasl.mechanism": "SCRAM-SHA-256",
        "sasl.username": os.environ["SCRAM_USERNAME"],
        "sasl.password": os.environ["SCRAM_PASSWORD"],
        "ssl.ca.location": "/certs/ca.crt",
    }


def sr_get(path, sr_url=SR_URL):
    resp = requests.get(f"{sr_url}{path}", timeout=10)
    resp.raise_for_status()
    return resp.json()


def _resolve_named_schema(subject, version, named_schemas, sr_url):
    """Parse a referenced subject (and anything it references, recursively)
    into fastavro's named_schemas, so named types like
    com.redpanda.demo.Address resolve when parsing the referencing schema."""
    data = sr_get(f"/subjects/{subject}/versions/{version}", sr_url)
    for ref in data.get("references", []):
        _resolve_named_schema(ref["subject"], ref["version"], named_schemas, sr_url)
    fastavro.parse_schema(json.loads(data["schema"]), named_schemas=named_schemas)


def parse_avro(schema_doc, sr_url=SR_URL):
    """Turn a Schema Registry response ({"schema": ..., "references": [...]})
    into a fully resolved fastavro schema."""
    named_schemas = {}
    for ref in schema_doc.get("references", []):
        _resolve_named_schema(ref["subject"], ref["version"], named_schemas, sr_url)
    return fastavro.parse_schema(json.loads(schema_doc["schema"]), named_schemas=named_schemas)
