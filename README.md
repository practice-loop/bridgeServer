# Railway 隐蔽代理一键模板

一个容器同时提供两条通道：

| 通道 | 入口 | 说明 |
|---|---|---|
| WSS 主通道 | `https://<Railway 域名>:443`，随机 WS 路径 | 走 Railway 边缘 HTTPS，TLS 1.3，证书自动 |
| Reality 备通道 | `<Railway TCP 代理域名>:<端口>` → 容器 423 | 伪装 `www.microsoft.com`，抗主动探测，标准 X25519 |

打开订阅地址就能拿到 Clash Verge / mihomo 配置，服务端不需要任何手动修改。

## 一键部署

1. 把本目录推到 GitHub 仓库（公开或私有都行）。
2. Railway → **New Project** → **Deploy from GitHub repo** → 选中仓库。
3. 进入服务 → **Settings → Networking → Generate Domain**，端口填 `15849`。
4. 打开 **Deploy Logs**，找到一行：

```
SUB_URL=https://<域名>/s/<token>.yaml
```

5. 浏览器打开该地址，拿到 YAML；在 Clash Verge 里 **配置文件 → 导入 → 远程**，粘贴 `SUB_URL`。

可选：**Settings → Networking → TCP Proxy**，目标端口填 `423`。Railway 会自动注入 `RAILWAY_TCP_PROXY_DOMAIN` 与 `RAILWAY_TCP_PROXY_PORT`，模板读到后自动多生成一条 Reality 节点，订阅里出现 `pw-reality`。

订阅内容里的 `server`、`servername`、`Host` 使用**请求时的 Host 头**，换域名、绑自定义域名、走 CDN 都不用重新生成，打开哪个域名就用哪个域名。

## 订阅端点

| 路径 | 返回 |
|---|---|
| `/` | 自动跳转到当前订阅 |
| `/s/<token>.yaml` | Clash Verge / mihomo YAML |
| `/s/<token>.yaml.info` | JSON：域名、WS 路径、UUID、Reality 参数 |

`<token>` 为 48 位十六进制随机串（192 位随机熵）。其余路径返回 `404 Not Found`。

## 环境变量

全部可选，默认自动生成并写入 `/data/state.env`。

| 变量 | 作用 | 默认 |
|---|---|---|
| `UUID` | VLESS 用户 ID | 随机 32 位十六进制 |
| `SUB_TOKEN` | 订阅路径令牌 | 随机 48 位十六进制（192 位熵） |
| `WS_PATH` | WebSocket 路径 | `/api/v1/stream-<12 位随机>` |
| `REALITY_SHORT_ID` | Reality shortId | 随机 16 位十六进制 |
| `REALITY_SNI` | Reality 伪装目标 | `www.microsoft.com` |
| `PORT` | Caddy 监听端口 | `15849` |
| `WS_BACKEND_PORT` | sing-box WS 后端端口 | `10000` |
| `REALITY_PORT` | Reality 监听端口 | `423` |
| `PUBLIC_DOMAIN` | 仅用于日志里拼订阅地址 | 取 `RAILWAY_PUBLIC_DOMAIN` |
| `TCP_DOMAIN` / `TCP_PORT` | Reality 对外入口 | 取 Railway TCP 代理变量 |

`PORT` 说明：Railway 注入 `PORT` 时以注入值为准；在 Variables 里显式写 `PORT=15849`，域名目标端口就固定 15849。

## 架构

```
浏览器 / Clash Verge
      │  HTTPS 443
      ▼
Railway 边缘（TLS 终止、证书管理）
      │  HTTP 到容器 15849
      ▼
Caddy :15849 ── /s/<token>.yaml      → 动态订阅（Host 取自请求头）
      │        └ /api/v1/stream-xxxx → 反代 127.0.0.1:10000
      ▼
sing-box ── VLESS + WS（两端 early data 设置保持一致）
      └───── VLESS + Reality :423（仅启用 TCP 代理时）
```

Caddy 将随机 WS 路径反代给 sing-box，按令牌提供订阅，并把根路径跳转到当前订阅；其他路径返回 404。

## 隐蔽与匿名设计

- WS 路径随机生成，形态像普通 API 端点，不是 `/ws`。
- 订阅路径为 48 位十六进制随机 token，随机熵 192 位。
- Caddy 访问日志 `output discard`，容器内不留访问记录。
- 删除 `Server` 响应头，抹掉 Caddy 指纹。
- 除根路径、订阅路径和 WS 路径外，其余请求返回纯 `404`。
- `X-Robots-Tag: noindex`，搜索引擎不收录。
- Reality 伪装目标 `www.microsoft.com`，主动探测拿到真微软证书与 TLS 1.3 握手，ALPN 为 h2。
- 模板不采集任何身份字段，不做统计，不探测客户端环境。
- 用独立邮箱、独立浏览器容器部署，支付方式与日常账号解耦，出口 IP 与个人身份之间不留直接关联。
- 直接用 Railway 分配的域名，不绑个人域名，不填真实姓名。

## 固定配置（重启不换参数）

默认状态写入 `/data/state.env`。挂载 Volume 到 `/data` 后，重部署会复用其中的参数；未挂载 Volume 时，容器重建会生成新参数。

## 速度参考（100 MB 单流，Hetzner 源站）

| 通道 | 吞吐 |
|---|---|
| WSS（Railway 边缘 + Caddy + sing-box） | 40.6 MB/s |
| Reality（Railway TCP 代理 + sing-box） | 42.4 MB/s |

两条通道都接近容器直连带宽。Reality 默认不走 Vision：sing-box 的 Vision 实现会把吞吐砍到约一半，模板已关闭。

## 常见问题

- **订阅 404**：使用当前部署日志里的 `SUB_URL`；挂载 Volume 前创建的旧令牌不会随新 Volume 自动迁移。
- **节点连接超时**：先刷新订阅；客户端与 sing-box 服务端的 WebSocket early data 均设为 2048 字节，并使用 `Sec-WebSocket-Protocol`。
- **订阅里没有 pw-reality**：TCP Proxy 没开，或 Railway 没有注入 `RAILWAY_TCP_PROXY_*`。开一次 TCP Proxy（目标端口 423）后重新部署。
- **Reality 节点超时**：确认 TCP Proxy 目标端口是 `423`，Deploy Logs 里 sing-box 没有报错。
- **域名变了**：订阅按请求 Host 动态生成，打开新域名下的同一路径即可，不用重新部署。
- **想换伪装目标**：设置 `REALITY_SNI` 为任意支持 TLS 1.3 的站点域名，重新部署。

## 本地验证

```bash
docker build -t railway-proxy .
docker run --rm -p 15849:15849 -p 423:423 \
  -e PUBLIC_DOMAIN=example.com \
  -e RAILWAY_TCP_PROXY_DOMAIN=example.com \
  -e RAILWAY_TCP_PROXY_PORT=4443 \
  railway-proxy
```

启动日志会打印 `SUB_URL`，浏览器打开即可拿到配置。