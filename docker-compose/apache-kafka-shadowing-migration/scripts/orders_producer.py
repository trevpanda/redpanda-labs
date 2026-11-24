#!/usr/bin/env python3
"""
Sample producer: writes a steady stream of Avro records, like a live
application would during a migration.

  orders     one record per second            (orders-value)
  customers  every 5th tick                   (customers-value)
  shipping   every 10th tick                  (shipping-value, with a
                                               nested Address record)

Records are framed in the Confluent wire format (0x00 magic byte, 4-byte
schema ID, Avro body), with the schema ID looked up from the target
cluster's Schema Registry. Before cutover that's Karapace; after cutover
it's Redpanda Cloud, which returns the same IDs because Shadowing
preserved them.

Order IDs are prefixed with the target ("source-17", "cloud-1"), so you can
tell in the consumer's output which cluster each record was written to.

Waits until the topics and subjects exist (kafka-init and schema-init
create them at startup), so it also works if started early.
"""
import io
import struct
import sys
import time

import fastavro
from confluent_kafka import KafkaException, Producer
from confluent_kafka.admin import AdminClient

from lab_common import KAFKA_CONFIG, TARGET, TOPICS, describe_target, parse_avro, sr_get

SUBJECTS = ["orders-value", "customers-value", "shipping-value"]
CITIES = [("1 Panda Way", "San Francisco", "94105"), ("221B Baker St", "London", "NW1 6XE"), ("5 Harbour Rd", "Sydney", "2000")]


def wait_for_topics():
    admin = AdminClient(KAFKA_CONFIG)
    while True:
        try:
            existing = set(admin.list_topics(timeout=10).topics)
        except KafkaException as exc:
            print(f"Waiting for Kafka: {exc}")
            time.sleep(5)
            continue
        missing = [t for t in TOPICS if t not in existing]
        if not missing:
            return
        print(f"Waiting for topics to be created: {', '.join(missing)}")
        time.sleep(5)


def wait_for_schemas():
    while True:
        try:
            existing = set(sr_get("/subjects"))
        except Exception as exc:  # registry not reachable yet
            print(f"Waiting for Schema Registry: {exc}")
            time.sleep(5)
            continue
        missing = [s for s in SUBJECTS if s not in existing]
        if not missing:
            return
        print(f"Waiting for schemas to be registered: {', '.join(missing)}")
        time.sleep(5)


def load_schema(subject):
    latest = sr_get(f"/subjects/{subject}/versions/latest")
    return latest["id"], latest["version"], parse_avro(latest)


def encode(schema_id, parsed_schema, record):
    buf = io.BytesIO()
    buf.write(struct.pack(">bI", 0, schema_id))
    fastavro.schemaless_writer(buf, parsed_schema, record)
    return buf.getvalue()


def on_delivery(err, msg):
    if err is not None:
        print(f"  delivery failed for {msg.topic()}: {err}", file=sys.stderr)


def main():
    print(f"orders-producer target: {describe_target()}")
    wait_for_topics()
    wait_for_schemas()

    schemas = {}
    for subject in SUBJECTS:
        schema_id, version, parsed = load_schema(subject)
        schemas[subject] = (schema_id, parsed)
        print(f"  {subject}: version {version}, schema ID {schema_id}")
    print()

    producer = Producer(KAFKA_CONFIG)
    tick = 0
    try:
        while True:
            tick += 1
            order_id = f"{TARGET}-{tick}"
            order = {"order_id": order_id, "amount": round(10 + (tick * 7.31) % 90, 2), "currency": "USD" if tick % 3 else "EUR"}
            sid, parsed = schemas["orders-value"]
            producer.produce("orders", key=order_id, value=encode(sid, parsed, order), on_delivery=on_delivery)
            print(f"produced orders     {order}")

            if tick % 5 == 0:
                customer = {"customer_id": f"cust-{TARGET}-{tick // 5}", "email": f"customer{tick // 5}@example.com"}
                sid, parsed = schemas["customers-value"]
                producer.produce("customers", key=customer["customer_id"], value=encode(sid, parsed, customer), on_delivery=on_delivery)
                print(f"produced customers  {customer}")

            if tick % 10 == 0:
                street, city, postal = CITIES[(tick // 10) % len(CITIES)]
                shipment = {"order_id": order_id, "destination": {"street": street, "city": city, "postal_code": postal}}
                sid, parsed = schemas["shipping-value"]
                producer.produce("shipping", key=order_id, value=encode(sid, parsed, shipment), on_delivery=on_delivery)
                print(f"produced shipping   {shipment}")

            producer.poll(0)
            time.sleep(1)
    except KeyboardInterrupt:
        pass
    finally:
        producer.flush(10)


if __name__ == "__main__":
    main()
