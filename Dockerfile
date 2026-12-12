FROM caddy:2.10-alpine

ARG SING_BOX_VERSION=1.14.9

ENV PORT=15849 \
    WS_BACKEND_PORT=10000 \
    REALITY_PORT=423

RUN apk add --no-cache ca-certificates curl tar \
 && curl -fsSL -o /tmp/sb.tar.gz "https://github.com/SagerNet/sing-box/releases/download/v${SING_BOX_VERSION}/sing-box-${SING_BOX_VERSION}-linux-amd64-musl.tar.gz" \
 && tar -xzf /tmp/sb.tar.gz -C /tmp \
 && mv "/tmp/sing-box-${SING_BOX_VERSION}-linux-amd64-musl/sing-box" /usr/local/bin/sing-box \
 && chmod +x /usr/local/bin/sing-box \
 && rm -rf /tmp/sb.tar.gz "/tmp/sing-box-${SING_BOX_VERSION}-linux-amd64-musl"

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 15849 423

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD test "$(curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:${PORT:-15849}/)" = "404" || exit 1

ENTRYPOINT ["/entrypoint.sh"]
