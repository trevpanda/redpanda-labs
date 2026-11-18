#!/usr/bin/env python3
"""
Consume the records written by produce_topic_data.py as a consumer group,
decoding the Confluent wire format by hand:

  byte 0     -> magic byte (always 0x00)
  bytes 1-4  -> big-endian uint32 schema ID
  bytes 5+   -> Avro binary body

Each schema ID is resolved against the Schema Registry (including
references, such as shipping-value -> address-value) and cached.

Offsets are committed, so running this again with the same GROUP_ID only
returns records produced since the last run. That's what the cutover step
relies on: the `orders-app` group's offsets are replicated to Redpanda, so
the app resumes on the new cluster exactly where it stopped on the old one.

Environment:
  BOOTSTRAP_SERVERS  Kafka cluster to read from (default: kafka-source)
  SR_URL             Schema Registry to resolve schema IDs (default: karapace)
  GROUP_ID           Consumer group (default: orders-app)
"""
import io
import os
import struct
import sys

import fastavro
from confluent_kafka import Consumer

from lab_common import BOOTSTRAP_SERVERS, SR_URL, kafka_security_config, parse_avro, sr_get

TOPICS = ["orders", "customers", "shipping"]
GROUP_ID = os.environ.get("GROUP_ID", "orders-app")
IDLE_POLLS_BEFORE_EXIT = 8


def decode(raw_bytes, schema_cache):
    magic, schema_id = struct.unpack(">bI", raw_bytes[:5])
    if magic != 0:
        raise ValueError(f"unexpected magic byte {magic!r}; not Confluent wire format")
    if schema_id not in schema_cache:
        schema_cache[schema_id] = parse_avro(sr_get(f"/schemas/ids/{schema_id}"))
        print(f"  (fetched and cached schema ID {schema_id} from {SR_URL})")
    return fastavro.schemaless_reader(io.BytesIO(raw_bytes[5:]), schema_cache[schema_id])


def main():
    print(f"Reading from Kafka bootstrap: {BOOTSTRAP_SERVERS}")
    print(f"Schema Registry:              {SR_URL}")
    print(f"Consumer group:               {GROUP_ID}")
    print()

    consumer = Consumer(
        {
            "bootstrap.servers": BOOTSTRAP_SERVERS,
            "group.id": GROUP_ID,
            # Only applies when the group has no committed offset yet.
            "auto.offset.reset": "earliest",
            "enable.auto.commit": False,
            **kafka_security_config(),
        }
    )
    consumer.subscribe(TOPICS)

    schema_cache = {}
    count = 0
    idle_polls = 0
    try:
        while idle_polls < IDLE_POLLS_BEFORE_EXIT:
            msg = consumer.poll(1.0)
            if msg is None:
                idle_polls += 1
                continue
            if msg.error():
                print(f"consumer error: {msg.error()}", file=sys.stderr)
                continue
            idle_polls = 0
            record = decode(msg.value(), schema_cache)
            count += 1
            print(f"[{msg.topic()}:{msg.partition()}@{msg.offset()}] key={msg.key().decode()} value={record}")
            consumer.commit(message=msg, asynchronous=False)
    finally:
        consumer.close()

    print()
    print(f"Done: consumed {count} record(s) as group '{GROUP_ID}'.")


if __name__ == "__main__":
    main()
