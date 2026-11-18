#!/bin/bash
# Create ACLs on kafka-source for a few application principals, so the
# shadow link's security_sync_options has real entries to replicate.
#
# kafka-source runs the KRaft StandardAuthorizer in default-allow mode with
# ANONYMOUS and the shadow-link SCRAM user as super users (see
# docker-compose.yml), so these ACLs are real, stored, and replicable
# without locking the lab itself out. The principals below don't need to
# exist as SCRAM users for their ACLs to be created.
#
# Runs kafka-acls.sh inside kafka-source via `docker exec`, against the
# loopback-only plaintext BROKER listener.
set -euo pipefail

BROKER="127.0.0.1:9095"

acl() {
  echo "+ kafka-acls.sh $*"
  docker exec kafka-source /opt/kafka/bin/kafka-acls.sh --bootstrap-server "$BROKER" "$@"
  echo
}

echo "Creating ACLs on kafka-source..."
echo

# The consuming application: read orders and use its consumer group.
acl --add --allow-principal User:orders-app --operation Read --operation Describe --topic orders
acl --add --allow-principal User:orders-app --operation Read --group orders-app
# A producing application.
acl --add --allow-principal User:customers-app --operation Write --operation Describe --topic customers
# A prefixed (wildcard-style) grant, to check pattern types replicate.
acl --add --allow-principal User:ops --operation Describe --topic ship --resource-pattern-type prefixed
# A DENY rule, to check permission types replicate, not just ALLOW.
acl --add --deny-principal User:orders-app --operation Delete --topic shipping

echo "Current ACLs on kafka-source:"
docker exec kafka-source /opt/kafka/bin/kafka-acls.sh --bootstrap-server "$BROKER" --list
