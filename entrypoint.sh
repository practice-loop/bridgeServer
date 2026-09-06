#!/bin/sh
set -e

# Railway 把公网 HTTPS 流量转发到容器内的 $PORT。
# 服务器读 CODING_TOOLS_MCP_PORT，这里强制用 Railway 注入的 PORT（本地直跑时回落 8765）。
export CODING_TOOLS_MCP_HOST="${CODING_TOOLS_MCP_HOST:-0.0.0.0}"
export CODING_TOOLS_MCP_PORT="${PORT:-8765}"

# 非回环绑定必须带认证；未配置 AUTH_TOKEN / OAuth 时服务器会 fail-fast 并打印原因。
exec coding-tools-mcp
