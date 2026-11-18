#!/usr/bin/env python3
"""
Produce Avro-encoded records using the schemas registered by
register-schemas.sh and register-complex-schemas.sh.

Writes to three topics, following the default TopicNameStrategy
(topic name + "-value" = subject name):

  orders    -> orders-value      (simple Avro record)
  customers -> customers-value   (simple Avro record)
  shipping  -> shipping-value    (Avro record that REFERENCES address-value)

Records are framed by hand in the Confluent wire format -- a 0x00 magic
byte, a 4-byte big-endian schema ID, then the Avro binary body -- rather
than with a serializer library, to make explicit that the schema ID inside
every record is what has to survive the migration.

Environment:
  BOOTSTRAP_SERVERS  Kafka cluster to write to (default: kafka-source)
  SR_URL             Schema Registry to look up schema IDs (default: karapace)
  BATCH              Batch number, used to make record keys unique per run
                     (default: 1). The cutover step produces BATCH=2 to the
                     Redpanda cluster.
"""
import io
import os
import struct
import sys

import fastavro
from confluent_kafka import Producer

from lab_common import BOOTSTRAP_SERVERS, SR_URL, kafka_security_config, parse_avro, sr_get

MAGIC_BYTE = 0
BATCH = int(os.environ.get("BATCH", "1"))


def load_schema(subject):
    """Return (schema ID, parsed schema) for a subject's latest version."""
    latest = sr_get(f"/subjects/{subject}/versions/latest")
    return latest["id"], parse_avro(latest)


def encode(schema_id, parsed_schema, record):
    buf = io.BytesIO()
    buf.write(struct.pack(">bI", MAGIC_BYTE, schema_id))
    fastavro.schemaless_writer(buf, parsed_schema, record)
    return buf.getvalue()


def delivery_report(err, msg):
    if err is not None:
        print(f"  delivery failed for {msg.topic()}: {err}", file=sys.stderr)
    else:
        print(f"  delivered to {msg.topic()} [partition {msg.partition()}, offset {msg.offset()}]")


def main():
    print(f"Writing to Kafka bootstrap: {BOOTSTRAP_SERVERS}")
    print(f"Schema Registry:            {SR_URL}")
    print(f"Batch:                      {BATCH}")
    print()

    producer = Producer({"bootstrap.servers": BOOTSTRAP_SERVERS, **kafka_security_config()})

    print("Loading schemas...")
    orders_id, orders_schema = load_schema("orders-value")
    customers_id, customers_schema = load_schema("customers-value")
    shipping_id, shipping_schema = load_schema("shipping-value")
    print(f"  orders-value    -> schema ID {orders_id}")
    print(f"  customers-value -> schema ID {customers_id}")
    print(f"  shipping-value  -> schema ID {shipping_id} (references address-value)")
    print()

    base = BATCH * 1000
    orders = [
        {"order_id": f"ord-{base + 1}", "amount": 42.50, "currency": "USD"},
        {"order_id": f"ord-{base + 2}", "amount": 17.25, "currency": "EUR"},
        {"order_id": f"ord-{base + 3}", "amount": 99.99, "currency": "USD"},
    ]
    customers = [
        {"customer_id": f"cust-{base + 500}", "email": f"alex+{BATCH}@example.com"},
        {"customer_id": f"cust-{base + 501}", "email": f"sam+{BATCH}@example.com"},
    ]
    shipments = [
        {
            "order_id": f"ord-{base + 1}",
            "destination": {"street": "1 Panda Way", "city": "San Francisco", "postal_code": "94105"},
        },
    ]

    print("Producing to 'orders'...")
    for order in orders:
        producer.produce("orders", key=order["order_id"],
                         value=encode(orders_id, orders_schema, order), callback=delivery_report)

    print("Producing to 'customers'...")
    for customer in customers:
        producer.produce("customers", key=customer["customer_id"],
                         value=encode(customers_id, customers_schema, customer), callback=delivery_report)

    print("Producing to 'shipping' (uses a schema reference)...")
    for shipment in shipments:
        producer.produce("shipping", key=shipment["order_id"],
                         value=encode(shipping_id, shipping_schema, shipment), callback=delivery_report)

    remaining = producer.flush(15)
    if remaining:
        print(f"{remaining} record(s) were not delivered", file=sys.stderr)
        sys.exit(1)
    print()
    print("Done.")


if __name__ == "__main__":
    main()
