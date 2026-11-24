# Envoy: HTTP basic auth in front of Karapace (TEMPLATE)
# ======================================================
#
# Rendered into config/envoy.yaml by the registry-proxy-config-init service,
# which fills in ${SR_BASIC_USERNAME} and ${SR_BASIC_SHA} (a SHA-1 hash of
# SR_BASIC_PASSWORD from secrets/lab-credentials.env). Edit this file, not
# the rendered (gitignored) copy.
#
# bore-registry publishes this listener at http://bore.pub:$BORE_REGISTRY_PORT
# and the shadow link authenticates with SR_BASIC_USERNAME / SR_BASIC_PASSWORD.
#
# Plain HTTP: bore forwards raw TCP and doesn't add TLS, so the password and
# schemas cross the internet unencrypted. Acceptable for this demo only.
static_resources:
  listeners:
    - name: registry
      address:
        socket_address: {address: 0.0.0.0, port_value: 8080}
      filter_chains:
        - filters:
            - name: envoy.filters.network.http_connection_manager
              typed_config:
                "@type": type.googleapis.com/envoy.extensions.filters.network.http_connection_manager.v3.HttpConnectionManager
                stat_prefix: registry
                # One line per request on stdout, so
                # `docker compose logs registry-proxy` shows what the shadow
                # link asks Karapace for.
                access_log:
                  - name: envoy.access_loggers.stdout
                    typed_config:
                      "@type": type.googleapis.com/envoy.extensions.access_loggers.stream.v3.StdoutAccessLog
                route_config:
                  virtual_hosts:
                    - name: karapace
                      domains: ["*"]
                      routes:
                        - match: {prefix: "/"}
                          route: {cluster: karapace}
                http_filters:
                  # Rejects requests without valid credentials with 401.
                  # Envoy's basic auth filter only accepts htpasswd SHA hashes.
                  - name: envoy.filters.http.basic_auth
                    typed_config:
                      "@type": type.googleapis.com/envoy.extensions.filters.http.basic_auth.v3.BasicAuth
                      users:
                        inline_string: "${SR_BASIC_USERNAME}:{SHA}${SR_BASIC_SHA}"
                  - name: envoy.filters.http.router
                    typed_config:
                      "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router

  clusters:
    - name: karapace
      type: STRICT_DNS
      connect_timeout: 5s
      load_assignment:
        cluster_name: karapace
        endpoints:
          - lb_endpoints:
              - endpoint:
                  address:
                    socket_address: {address: karapace, port_value: 8081}
