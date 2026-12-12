#!/bin/sh
set -eu

DATA_DIR=/data
SB_BIN=/usr/local/bin/sing-box

mkdir -p "$DATA_DIR" /etc/sing-box /etc/caddy

rand_hex() {
  od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'
}

# ---------- 读取或生成状态 ----------
if [ -f "$DATA_DIR/state.env" ]; then
  # shellcheck disable=SC1090
  . "$DATA_DIR/state.env"
fi

UUID="${UUID:-$(rand_hex 16)}"
SUB_TOKEN="${SUB_TOKEN:-$(rand_hex 24)}"
WS_PATH="${WS_PATH:-/api/v1/stream-$(rand_hex 6)}"
REALITY_SHORT_ID="${REALITY_SHORT_ID:-$(rand_hex 8)}"
PUBLIC_DOMAIN="${PUBLIC_DOMAIN:-${RAILWAY_PUBLIC_DOMAIN:-}}"
PORT="${PORT:-15849}"
WS_BACKEND_PORT="${WS_BACKEND_PORT:-10000}"
REALITY_PORT="${REALITY_PORT:-423}"
TCP_DOMAIN="${TCP_DOMAIN:-${RAILWAY_TCP_PROXY_DOMAIN:-}}"
TCP_PORT="${TCP_PORT:-${RAILWAY_TCP_PROXY_PORT:-}}"
REALITY_SNI="${REALITY_SNI:-www.microsoft.com}"

if [ -n "$TCP_DOMAIN" ] && [ -n "$TCP_PORT" ] && { [ -z "${REALITY_PRIVATE_KEY:-}" ] || [ -z "${REALITY_PUBLIC_KEY:-}" ]; }; then
  KP="$("$SB_BIN" generate reality-keypair)"
  REALITY_PRIVATE_KEY="$(printf '%s\n' "$KP" | awk '/PrivateKey/{print $2}')"
  REALITY_PUBLIC_KEY="$(printf '%s\n' "$KP" | awk '/PublicKey/{print $2}')"
fi

cat > "$DATA_DIR/state.env" <<STATE
UUID=$UUID
SUB_TOKEN=$SUB_TOKEN
WS_PATH=$WS_PATH
REALITY_SHORT_ID=$REALITY_SHORT_ID
REALITY_PRIVATE_KEY=${REALITY_PRIVATE_KEY:-}
REALITY_PUBLIC_KEY=${REALITY_PUBLIC_KEY:-}
STATE
chmod 600 "$DATA_DIR/state.env"

# ---------- sing-box 配置 ----------
{
  printf '{\n'
  printf '  "log": {"level": "warn", "timestamp": true},\n'
  printf '  "inbounds": [\n'
  printf '    {"type":"vless","tag":"ws-in","listen":"127.0.0.1","listen_port":%s,' "$WS_BACKEND_PORT"
  printf '"users":[{"uuid":"%s"}],' "$UUID"
  printf '"transport":{"type":"ws","path":"%s","max_early_data":2048,"early_data_header_name":"Sec-WebSocket-Protocol"}}' "$WS_PATH"
  if [ -n "$TCP_DOMAIN" ] && [ -n "$TCP_PORT" ]; then
    printf ',\n'
    printf '    {"type":"vless","tag":"reality-in","listen":"0.0.0.0","listen_port":%s,' "$REALITY_PORT"
    printf '"users":[{"uuid":"%s"}],' "$UUID"
    printf '"tls":{"enabled":true,"server_name":"%s",' "$REALITY_SNI"
    printf '"reality":{"enabled":true,"handshake":{"server":"%s","server_port":443},' "$REALITY_SNI"
    printf '"private_key":"%s","short_id":["%s"]}}}' "$REALITY_PRIVATE_KEY" "$REALITY_SHORT_ID"
  fi
  printf '\n  ],\n'
  printf '  "outbounds": [{"type": "direct", "tag": "direct"}]\n'
  printf '}\n'
} > /etc/sing-box/config.json

# ---------- 可选节点片段 ----------
REALITY_BLOCK=""
REALITY_JSON="null"
PROXY_LIST="      - pw-wss"
if [ -n "$TCP_DOMAIN" ] && [ -n "$TCP_PORT" ]; then
  REALITY_BLOCK="  - name: \"pw-reality\"
    type: vless
    server: $TCP_DOMAIN
    port: $TCP_PORT
    uuid: $UUID
    network: tcp
    tls: true
    servername: $REALITY_SNI
    client-fingerprint: chrome
    udp: true
    reality-opts:
      public-key: $REALITY_PUBLIC_KEY
      short-id: $REALITY_SHORT_ID"
  REALITY_JSON="{\"server\":\"$TCP_DOMAIN\",\"port\":$TCP_PORT,\"sni\":\"$REALITY_SNI\",\"public_key\":\"$REALITY_PUBLIC_KEY\",\"short_id\":\"$REALITY_SHORT_ID\"}"
  PROXY_LIST="$PROXY_LIST
      - pw-reality"
fi

# ---------- Caddyfile ----------
cat > /etc/caddy/Caddyfile <<CADDY
{
  auto_https off
  admin off
  log {
    output discard
  }
}

:$PORT {
  header -Server
  header X-Robots-Tag "noindex"

  handle $WS_PATH {
    reverse_proxy 127.0.0.1:$WS_BACKEND_PORT
  }

  handle /s/$SUB_TOKEN.yaml {
    header Content-Type "text/yaml; charset=utf-8"
    header Cache-Control "no-store"
    respond <<YAML
mixed-port: 7890
allow-lan: false
mode: rule
log-level: warning
ipv6: false
unified-delay: true
tcp-concurrent: true
dns:
  enable: true
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  nameserver:
    - https://1.1.1.1/dns-query
    - https://8.8.8.8/dns-query
  fallback:
    - tls://1.1.1.1:853
    - tls://8.8.8.8:853
proxies:
  - name: "pw-wss"
    type: vless
    server: {http.request.host}
    port: 443
    uuid: $UUID
    network: ws
    tls: true
    servername: {http.request.host}
    client-fingerprint: chrome
    udp: true
    ws-opts:
      path: "$WS_PATH"
      headers:
        Host: {http.request.host}
      max-early-data: 2048
      early-data-header-name: Sec-WebSocket-Protocol
$REALITY_BLOCK
proxy-groups:
  - name: "PROXY"
    type: select
    proxies:
$PROXY_LIST
rules:
  - MATCH,PROXY
YAML
  }

  handle /s/$SUB_TOKEN.yaml.info {
    header Content-Type "application/json; charset=utf-8"
    header Cache-Control "no-store"
    respond <<JSON
{"domain":"{http.request.host}","port":443,"path":"$WS_PATH","uuid":"$UUID","reality":$REALITY_JSON}
JSON
  }

  handle / {
    redir / /s/$SUB_TOKEN.yaml 302
  }

  handle {
    respond "Not Found" 404
  }
}
CADDY

# ---------- 配置校验 ----------
"$SB_BIN" check -c /etc/sing-box/config.json
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile

# ---------- 启动 ----------
echo "SUB_URL=https://${PUBLIC_DOMAIN:-<your-domain>}/s/$SUB_TOKEN.yaml"
echo "SUB_INFO=https://${PUBLIC_DOMAIN:-<your-domain>}/s/$SUB_TOKEN.yaml.info"

"$SB_BIN" run -c /etc/sing-box/config.json &
SB_PID=$!
caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
CADDY_PID=$!

trap 'kill "$SB_PID" "$CADDY_PID" 2>/dev/null || true' INT TERM

while kill -0 "$SB_PID" 2>/dev/null && kill -0 "$CADDY_PID" 2>/dev/null; do
  sleep 5
done
kill "$SB_PID" "$CADDY_PID" 2>/dev/null || true
exit 1