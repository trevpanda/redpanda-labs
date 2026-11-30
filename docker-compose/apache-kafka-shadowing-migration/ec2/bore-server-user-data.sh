#!/bin/bash
# EC2 user data: run a private bore server for this lab.
#
# Paste this into "Advanced details > User data" when you launch an Amazon
# Linux 2023 instance (x86_64 or arm64). It installs Docker and runs
# `bore server` as a container that restarts automatically, including after
# a reboot.
#
# Ports (open them in the instance's security group):
#   7835          bore control port. Open it to YOUR IP only: anyone who can
#                 reach it can open tunnels on this server.
#   20000-20099   tunnel ports. Open them to wherever Redpanda Cloud connects
#                 from (your BYOC cluster's NAT gateway IPs), or 0.0.0.0/0
#                 for a short demo. Kafka still requires TLS + SCRAM, and the
#                 Schema Registry requires basic auth.
#
# To change the tunnel port range, edit MIN_PORT/MAX_PORT here, the
# security group rule, and BORE_PORT_MIN/BORE_PORT_MAX in the lab's .env.
set -euxo pipefail

BORE_VERSION=0.6.0
MIN_PORT=20000
MAX_PORT=20099

dnf install -y docker
systemctl enable --now docker

docker rm -f bore-server 2>/dev/null || true
docker run -d --name bore-server --restart unless-stopped --network host \
  "ekzhang/bore:${BORE_VERSION}" server --min-port "$MIN_PORT" --max-port "$MAX_PORT"
