# Railway 部署用工具桥（coding-tools-mcp）
# 从 PyPI 安装发布版 0.3.0；实际监听端口由 Railway 注入的 PORT 决定。

FROM python:3.12-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    CODING_TOOLS_MCP_HOST=0.0.0.0 \
    CODING_TOOLS_MCP_WORKSPACE=/workspace \
    CODING_TOOLS_MCP_PERMISSION_MODE=trusted \
    CODING_TOOLS_MCP_AUTH_TOKEN=123456

# 工具桥通过 exec_command 运行命令，至少需要 git。
# 若代码库还需要 node/npm、go、rust 等工具链，在这里追加对应包。
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        tini \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir "coding-tools-mcp==0.3.0" \
    && mkdir -p /workspace

# build context 是本目录（作为独立仓库 push 到 Railway）。
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN sed -i 's/\r$//' /usr/local/bin/entrypoint.sh \
    && chmod +x /usr/local/bin/entrypoint.sh

# 实际监听端口由 Railway 注入的 PORT 决定（见 entrypoint.sh）。
EXPOSE 8765

# tini 作为 PID 1 负责回收 exec_command 产生的子进程（僵尸进程 reaping）。
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
