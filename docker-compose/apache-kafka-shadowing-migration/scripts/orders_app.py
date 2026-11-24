#!/usr/bin/env python3
"""
Sample consumer: the `orders-app` consumer group, reading orders,
customers, and shipping and decoding each record against the target
cluster's Schema Registry.

It commits after every record. When partitions are assigned, it logs the
committed offset it's resuming from, so after cutover you can see that it
picks up on Redpanda Cloud exactly where it stopped on Apache Kafka:
Shadowing replicated the group's committed offsets, and preserved the
topics' offsets, so no translation is needed.
"""
import io
import signal
import struct
import sys

import fastavro
from confluent_kafka import Consumer, OFFSET_INVALID

from lab_common import KAFKA_CONFIG, TOPICS, describe_target, parse_avro, sr_get

GROUP_ID = "orders-app"
running = True


def stop(*_):
    global running
    running = False


def on_assign(consumer, partitions):
    committed = consumer.committed(partitions, timeout=10)
    for tp in sorted(committed, key=lambda p: (p.topic, p.partition)):
        where = "no committed offset, starting from earliest" if tp.offset == OFFSET_INVALID else f"resuming at committed offset {tp.offset}"
        print(f"assigned {tp.topic}:{tp.partition} -- {where}")


def decode(raw, cache):
    magic, schema_id = struct.unpack(">bI", raw[:5])
    if magic != 0:
        raise ValueError(f"unexpected magic byte {magic!r}; not Confluent wire format")
    if schema_id not in cache:
        cache[schema_id] = parse_avro(sr_get(f"/schemas/ids/{schema_id}"))
        print(f"(resolved schema ID {schema_id})")
    return fastavro.schemaless_reader(io.BytesIO(raw[5:]), cache[schema_id])


def main():
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    print(f"orders-app target: {describe_target()}, group {GROUP_ID}")

    consumer = Consumer({
        **KAFKA_CONFIG,
        "group.id": GROUP_ID,
        # Only used when the group has no committed offset for a partition.
        "auto.offset.reset": "earliest",
        "enable.auto.commit": False,
    })
    consumer.subscribe(TOPICS, on_assign=on_assign)

    cache = {}
    try:
        while running:
            msg = consumer.poll(1.0)
            if msg is None:
                continue
            if msg.error():
                print(f"consumer error: {msg.error()}", file=sys.stderr)
                continue
            record = decode(msg.value(), cache)
            print(f"consumed {msg.topic()}:{msg.partition()}@{msg.offset()} {record}")
            consumer.commit(message=msg, asynchronous=False)
    finally:
        # Leaves the group cleanly, so the group is empty when you fail over.
        consumer.close()
        print("orders-app stopped")


if __name__ == "__main__":
    main()
