"""
Shared connection settings and Avro helpers for orders_producer.py and
orders_app.py.

APP_TARGET picks the cluster:

  source  Apache Kafka (kafka-source, SASL_SSL with the lab's demo CA) and
          Karapace (plain HTTP inside Docker). The default.
  cloud   The Redpanda Cloud cluster, using CLOUD_* settings from cloud.env.
          SASL_SSL with SCRAM-SHA-256 and the system CA bundle; Schema
          Registry with HTTP basic auth using the same credentials.

Only the connection settings change between the two. Topic names, schema
IDs, and the consumer group stay the same, which is the point of the
migration.
"""
import json
import os
import sys

import fastavro
import requests

TARGET = os.environ.get("APP_TARGET", "source").strip().lower()
TOPICS = ["orders", "customers", "shipping"]


def _require(name):
    value = os.environ.get(name, "").strip()
    if not value:
        sys.exit(f"{name} is not set. Fill in cloud.env (see cloud.env.example) before using APP_TARGET=cloud.")
    return value


if TARGET == "source":
    KAFKA_CONFIG = {
        "bootstrap.servers": "kafka-source:29092",
        "security.protocol": "SASL_SSL",
        "sasl.mechanism": "SCRAM-SHA-256",
        "sasl.username": os.environ["SCRAM_USERNAME"],
        "sasl.password": os.environ["SCRAM_PASSWORD"],
        "ssl.ca.location": "/certs/ca.crt",
    }
    SR_URL = "http://karapace:8081"
    SR_AUTH = None
elif TARGET == "cloud":
    KAFKA_CONFIG = {
        "bootstrap.servers": _require("CLOUD_BOOTSTRAP_SERVERS"),
        "security.protocol": "SASL_SSL",
        "sasl.mechanism": "SCRAM-SHA-256",
        "sasl.username": _require("CLOUD_USERNAME"),
        "sasl.password": _require("CLOUD_PASSWORD"),
        # Redpanda Cloud uses publicly trusted certificates.
        "ssl.ca.location": "probe",
    }
    SR_URL = _require("CLOUD_SR_URL").rstrip("/")
    SR_AUTH = (os.environ["CLOUD_USERNAME"], os.environ["CLOUD_PASSWORD"])
else:
    sys.exit(f"APP_TARGET must be 'source' or 'cloud', not {TARGET!r}")


def describe_target():
    return f"{TARGET} (Kafka {KAFKA_CONFIG['bootstrap.servers']}, Schema Registry {SR_URL})"


def sr_get(path):
    resp = requests.get(f"{SR_URL}{path}", auth=SR_AUTH, timeout=10)
    resp.raise_for_status()
    return resp.json()


def _resolve_named_schema(subject, version, named_schemas):
    """Parse a referenced subject (recursively) into fastavro's named_schemas,
    so named types like com.redpanda.demo.Address resolve."""
    data = sr_get(f"/subjects/{subject}/versions/{version}")
    for ref in data.get("references", []):
        _resolve_named_schema(ref["subject"], ref["version"], named_schemas)
    fastavro.parse_schema(json.loads(data["schema"]), named_schemas=named_schemas)


def parse_avro(schema_doc):
    """Turn a Schema Registry response ({"schema": ..., "references": [...]})
    into a fully resolved fastavro schema."""
    named_schemas = {}
    for ref in schema_doc.get("references", []):
        _resolve_named_schema(ref["subject"], ref["version"], named_schemas)
    return fastavro.parse_schema(json.loads(schema_doc["schema"]), named_schemas=named_schemas)
