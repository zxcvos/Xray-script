FROM ubuntu:jammy

RUN set -eu; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in \
        amd64|arm64) ;; \
        *) printf 'Cloudflare WARP is not available for %s (supported: amd64, arm64)\n' "$arch" >&2; exit 1 ;; \
    esac; \
    export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl gpg socat; \
    curl -fsSL https://pkg.cloudflareclient.com/pubkey.gpg -o /tmp/cloudflare-warp-key; \
    gpg --batch --dearmor --output /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg /tmp/cloudflare-warp-key; \
    rm -f /tmp/cloudflare-warp-key; \
    printf 'deb [arch=%s signed-by=/usr/share/keyrings/cloudflare-warp-archive-keyring.gpg] https://pkg.cloudflareclient.com/ jammy main\n' "$arch" \
        > /etc/apt/sources.list.d/cloudflare-client.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends cloudflare-warp; \
    rm -rf /var/lib/apt/lists/*

COPY startup.sh /bin/startup.sh
RUN chmod a+x /bin/startup.sh
ENTRYPOINT [ "/bin/startup.sh" ]
