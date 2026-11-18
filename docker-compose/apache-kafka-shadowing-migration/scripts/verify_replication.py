#!/usr/bin/env python3
"""
Compare the source (Karapace) and destination (Redpanda) Schema Registries
subject by subject: version numbers, schema IDs, schema types, references,
and subject-level compatibility.

Schema IDs matter most: every record on the wire embeds one, so if an ID
pointed at a different schema after migration, consumers would decode
garbage. Exits non-zero on any mismatch.

Environment:
  SOURCE_SR  default http://karapace:8081
  DEST_SR    default http://redpanda-shadow:8081
"""
import os
import sys

import requests

SOURCE_SR = os.environ.get("SOURCE_SR", "http://karapace:8081")
DEST_SR = os.environ.get("DEST_SR", "http://redpanda-shadow:8081")


def get(base, path):
    resp = requests.get(f"{base}{path}", timeout=10)
    if resp.status_code == 404:
        return None
    resp.raise_for_status()
    return resp.json()


def compatibility(base, subject):
    # Registries return 404 when a subject has no subject-level override.
    cfg = get(base, f"/config/{subject}")
    return (cfg or {}).get("compatibilityLevel", "(global default)")


def describe(base, subject):
    versions = get(base, f"/subjects/{subject}/versions") or []
    detail = []
    for v in versions:
        doc = get(base, f"/subjects/{subject}/versions/{v}") or {}
        refs = sorted((r["name"], r["subject"], r["version"]) for r in doc.get("references", []))
        detail.append((v, doc.get("id"), doc.get("schemaType", "AVRO"), refs))
    return {"versions": detail, "compatibility": compatibility(base, subject)}


def main():
    source_subjects = sorted(get(SOURCE_SR, "/subjects") or [])
    dest_subjects = sorted(get(DEST_SR, "/subjects") or [])

    print(f"Source      ({SOURCE_SR}): {len(source_subjects)} subjects")
    print(f"Destination ({DEST_SR}): {len(dest_subjects)} subjects")
    print()

    mismatches = 0
    for subject in source_subjects:
        src = describe(SOURCE_SR, subject)
        if subject not in dest_subjects:
            print(f"MISSING   {subject}: not on destination yet")
            mismatches += 1
            continue
        dst = describe(DEST_SR, subject)
        summary = ", ".join(f"v{v}=id {i} ({t})" for v, i, t, _ in src["versions"])
        if src == dst:
            print(f"MATCH     {subject}: {summary}; compatibility {src['compatibility']}")
        else:
            mismatches += 1
            print(f"MISMATCH  {subject}")
            print(f"            source:      {src}")
            print(f"            destination: {dst}")

    extra = sorted(set(dest_subjects) - set(source_subjects))
    for subject in extra:
        print(f"EXTRA     {subject}: only on destination")

    print()
    if mismatches:
        print(f"{mismatches} subject(s) differ. If replication is still catching up, wait one tail_interval and rerun.")
        sys.exit(1)
    print(f"All {len(source_subjects)} subjects match, including schema IDs.")


if __name__ == "__main__":
    main()
