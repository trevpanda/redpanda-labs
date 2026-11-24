# Shadow link configuration (TEMPLATE, rpk fallback)
# ==================================================
#
# The lab creates the shadow link in the Redpanda Cloud UI. This file is
# rendered into config/shadow-link.yaml with your bore tunnel addresses
# and credentials, as a reference for the same settings in YAML -- useful
# if your Cloud UI doesn't expose an option, or to script the link later.
#
# For a Cloud cluster, start from `rpk shadow config generate --for-cloud`
# and copy the sections below into it. Cloud configs refer to passwords by
# Cloud secret ID rather than inline values, and take the CA certificate
# inline rather than as a file path; the generated template shows the
# exact fields for your rpk version.
name: kafka-migration

client_options:
  # kafka-source's PUBLIC listener, through the bore tunnel.
  bootstrap_servers:
    - ${KAFKA_PUBLIC_HOST}:${KAFKA_PUBLIC_PORT}
  tls_settings:
    enabled: true
    # The lab's demo CA (certs/ca.crt). In the Cloud UI, paste it under
    # "Use a custom CA certificate".
    tls_file_settings:
      ca_path: certs/ca.crt
  authentication_configuration:
    scram_configuration:
      username: ${SCRAM_USERNAME}
      password: ${SCRAM_PASSWORD}
      scram_mechanism: SCRAM_SHA_256

# Topic data, with partitions and offsets preserved. _schemas is
# deliberately not included: schemas move through the Schema Registry API.
topic_metadata_sync_options:
  interval: 10s
  auto_create_shadow_topic_filters:
    - pattern_type: LITERAL
      filter_type: INCLUDE
      name: orders
    - pattern_type: LITERAL
      filter_type: INCLUDE
      name: customers
    - pattern_type: LITERAL
      filter_type: INCLUDE
      name: shipping
  start_at_earliest: {}

# Committed offsets for the sample consumer group.
consumer_offset_sync_options:
  interval: 10s
  group_filters:
    - pattern_type: LITERAL
      filter_type: INCLUDE
      name: orders-app

# ACLs for the application principals that kafka-init creates. Filtering by
# principal (rather than replicating everything) leaves you free to add
# ACLs for your own Cloud users on the shadow cluster.
security_sync_options:
  interval: 10s
  acl_filters:
    - resource_filter: {resource_type: ANY, pattern_type: ANY, name: ""}
      access_filter: {principal: "User:orders-app", operation: ANY, permission_type: ANY, host: ""}
    - resource_filter: {resource_type: ANY, pattern_type: ANY, name: ""}
      access_filter: {principal: "User:customers-app", operation: ANY, permission_type: ANY, host: ""}
    - resource_filter: {resource_type: ANY, pattern_type: ANY, name: ""}
      access_filter: {principal: "User:ops", operation: ANY, permission_type: ANY, host: ""}

# Schemas, via API mode: the shadow cluster polls Karapace's REST API
# (through registry-proxy and the bore tunnel, over HTTP with basic auth)
# and imports subjects, versions, schema IDs, and compatibility settings.
schema_registry_sync_options:
  shadow_schema_registry_api:
    source_url: ${KARAPACE_PUBLIC_URL}
    auth_options:
      basic:
        username: ${SR_BASIC_USERNAME}
        password: ${SR_BASIC_PASSWORD}
    tls_settings:
      enabled: false
    tail_interval: 10s
    full_sync_interval: 5m
    max_source_requests_per_second: 30
    # Karapace has no contexts, so the default context is the whole registry.
    source_filter:
      contexts: ["."]
      subjects: []
    destination:
      identity: {}
    unsupported_schema_feature_policy: REMOVE
