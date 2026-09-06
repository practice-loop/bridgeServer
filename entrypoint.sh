#!/bin/sh
set -e

# Railway 把公网 HTTPS 流量转发到容器内的 $PORT。
# 服务器读 CODING_TOOLS_MCP_PORT，这里强制用 Railway 注入的 PORT（本地直跑时回落 8765）。
export CODING_TOOLS_MCP_HOST="${CODING_TOOLS_MCP_HOST:-0.0.0.0}"
export CODING_TOOLS_MCP_PORT="${PORT:-8765}"

# 可选：WORKSPACE_REPO_URL 指向你的代码仓库（公开仓库直接填 URL；
# 私有仓库用带凭证的 URL：https://<PAT>@github.com/<user>/<repo>.git，之后 git push 也能用）。
# 工作区为空时自动 clone，让 ChatGPT 连上就有真代码可操作。
if [ -n "$WORKSPACE_REPO_URL" ] && [ ! -e /workspace/.git ] && [ -z "$(ls -A /workspace 2>/dev/null)" ]; then
    echo "Cloning workspace from $WORKSPACE_REPO_URL ..." >&2
    if ! git clone "$WORKSPACE_REPO_URL" /workspace; then
        echo "WARN: clone 失败，以空工作区启动；请检查 WORKSPACE_REPO_URL" >&2
    fi
fi

# 非回环绑定必须带认证；未配置 AUTH_TOKEN / OAuth 时服务器会 fail-fast 并打印原因。
exec coding-tools-mcp
