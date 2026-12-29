# hbbs-webrtc

在官方开源 [rustdesk-server](https://github.com/rustdesk/rustdesk-server) 的 `hbbs` 上添加 WebRTC 和原生 UDP 打洞信令后构建的 Docker 镜像，供 [rustdesk-web-client](https://github.com/suijiafeng/rustdesk-web-client) 的浏览器和网关使用。

- 构建使用本仓库 [patches](patches) 中的补丁。
- 上游基线为 [rustdesk-server `27dc6db`](https://github.com/rustdesk/rustdesk-server/tree/27dc6db47ff64aa03e8cfafdefcae7bb5ecd2441)（1.1.17）和 hbb_common `69cea8d`。
- `hbbr` 未做修改，镜像里一起提供，方便整套替换
- 镜像目录结构与官方 `rustdesk/rustdesk-server` 镜像相同（程序在 `/usr/bin`，数据在 `/root`），可以直接替换
- 支持 `linux/amd64`、`linux/arm64`

> 这不是 RustDesk 官方镜像。WebRTC 与原生 UDP 打洞分别由 `ENABLE_WEBRTC=Y` 和 `ENABLE_UDP_PUNCH=Y` 启用，两个开关相互独立，默认均关闭。

## 本次上游更新

从 `680b603` 升级到 `27dc6db`，包含 [4 个上游提交](https://github.com/rustdesk/rustdesk-server/compare/680b60395ecf99a76f74a1d934e453bb6e5e0aa2...27dc6db47ff64aa03e8cfafdefcae7bb5ecd2441)。现有 WebRTC、UDP 打洞补丁和各自的启用方式保持不变。

- WebSocket 端口支持配置可信反向代理和客户端 IP 请求头。
- 开源版 hbbs 转发中继请求时会移除控制端提供的令牌、控制权限和审计上下文。
- hbbs 会跳过超出单个 UDP 数据报容量的转发消息，继续处理后续消息。
- 上游更新了 rustls 0.23 系列至 0.23.48，并改用 crates.io 的 reqwest 0.12.28。

上游版本号仍为 `1.1.17`。使用同名镜像升级时请重新拉取并创建容器。要固定构建，可使用 `1.1.17-<本仓库提交的前七位>` 标签。

## 使用

只需要改两处：`image:` 换成本镜像，hbbs 加上 `ENABLE_WEBRTC=Y`。

```yaml
services:
  hbbs:
    image: ghcr.io/OWNER/hbbs-webrtc:1.1.17     # ← 原来是 rustdesk/rustdesk-server:latest
    command: hbbs -r rustdesk.example.com:21117
    environment:
      - ENABLE_WEBRTC=Y                          # ← 新增
    volumes:
      - ./data:/root                             # 不变：原来的数据库和 id_ed25519 密钥
    ports:
      - 21115:21115
      - 21116:21116
      - 21116:21116/udp
      - 21118:21118
    restart: unless-stopped

  hbbr:
    image: ghcr.io/OWNER/hbbs-webrtc:1.1.17     # 也可以继续用官方镜像
    command: hbbr
    volumes:
      - ./data:/root
    ports:
      - 21117:21117
      - 21119:21119
    restart: unless-stopped
```

```sh
docker compose pull && docker compose up -d
docker compose logs hbbs | head
```

WebRTC 要正常工作，还需要：
1. 网关设置 `RUSTDESK_ENABLE_WEBRTC=true`；
2. 被控端使用 RustDesk 1.5.3 或更新版本；
3. `./data` 目录下有 hbbs 的密钥 `id_ed25519`（正常部署都有）。没有密钥时补丁不会启用。

## 可选的 WebSocket 反向代理

以下配置只影响 hbbs 的 WebSocket 端口（默认 21118）和 hbbr 的 WebSocket 端口（默认 21119）。按各自前面的代理设置两个服务。普通 TCP、UDP 打洞和浏览器到 Web 网关的代理配置保持不变。

- `TRUSTED_PROXY_CIDRS` 指定允许提供客户端地址的代理 IP 或网段，多个值用逗号分隔。默认 `local` 包含回环、私网、链路本地和共享地址。建议只列出服务实际看到的代理地址。
- `IP_HEADER` 留空时优先读取 `X-Real-IP`，缺少该头时读取 `X-Forwarded-For`。可指定唯一的请求头名。对多级代理列表，从右向左选择第一个非可信代理地址。无需读取转发头时设为 `none`。
- 如代理只设置 `X-Forwarded-For`，请设置 `IP_HEADER=X-Forwarded-For`。确保代理按真实来源设置请求头，并限制代理后端端口的访问。无效的请求头名称或网段会阻止对应服务启动。

可在 [Compose 示例](docker-compose.example.yml) 中按需启用注释项。请把示例地址替换为实际代理地址。详见[上游环境变量说明](https://github.com/rustdesk/rustdesk-server/blob/27dc6db47ff64aa03e8cfafdefcae7bb5ecd2441/docs/environment-variables.md)。

## 可选的原生 UDP 打洞

此功能用于 Web 网关和被控端之间的 IPv4 桌面连接。打洞成功后，两端通过 KCP 传输 RustDesk 数据，画面无需经过 hbbr。浏览器到网关的 WebSocket 或 WebRTC 保持原样。

1. 使用包含 `patches/udp-punch.patch` 的镜像，在 hbbs 的 `environment` 中添加 `ENABLE_UDP_PUNCH=Y`。保留原有的 TCP 和 UDP 21116 映射，两个端口应指向同一 hbbs 实例。
2. 在配套 Web 网关上启用 `RUSTDESK_ENABLE_UDP_PUNCH=true` 并提供兼容的 KCP 程序。通过可信渠道核对目标 hbbs 的 `id_ed25519.pub`，将公钥填入 Web 客户端的服务器设置。请勿上传或填写私钥 `id_ed25519`。新增线路需要验证被控端身份并建立加密会话，未配置公钥时沿用原来的连接方式。
3. 确认被控端支持 RustDesk 原生 UDP 打洞，网关和被控端间允许双向 UDP。
4. 重新创建修改过环境变量的服务，再用设备 ID 建立桌面会话。在连接详情中查看网关到被控端这一段的协议。

hbbs 只向 UDP 探测的来源返回映射端口。网关须在 15 秒内通过同一出口 IPv4 的 TCP 连接提交匹配的端口。被控端的 UDP 回复必须与尚未完成的 TCP 请求、设备 ID 和注册 IP 匹配，且只能使用一次。UDP 映射探测每秒最多全局 1024 次、每个 IPv4 地址 48 次。强制中继、对称 NAT、WebRTC 协商、文件传输和未匹配的探测沿用原路径。

## 回退

仅停用原生 UDP 打洞时，先将网关的 `RUSTDESK_ENABLE_UDP_PUNCH` 设为 `false` 并重启网关，再从 hbbs 删除 `ENABLE_UDP_PUNCH`，执行 `docker compose up -d hbbs`。保留 `ENABLE_WEBRTC` 即可继续使用 WebRTC。

要停用两种扩展，可移除 hbbs 上的两个开关，或将 `image:` 改回原来的上游镜像。保留原有数据卷并执行 `docker compose up -d hbbs`。补丁不修改数据库结构，也不重新生成密钥。

## 测试与本地构建

CI 先在固定版本的源码上运行 hbbs 库和 hbbr 中继测试。通过后，分别构建 amd64 和 arm64 镜像。拉取请求只做测试和构建。如果推送到 `main` 时最后一条提交说明包含 `[no-publish]`，工作流也会跳过镜像仓库登录和发布。其他触发构建的 `main` 推送和手动运行保留发布流程。

```sh
docker build --target test .
docker build -t hbbs-webrtc:local .
```

在固定版本的 rustdesk-server 源码树中，按 Dockerfile 顺序应用 WebRTC 和 UDP 补丁后，运行 `cargo test --locked --lib --bin hbbr` 可检查代理来源、中继权限、UDP 转发大小、独立开关、映射时效、容量回收、限流、回包校验和旧线路回归。

## 升级上游版本

修改 `Dockerfile` 里的 `RUSTDESK_SERVER_REF` / `HBB_COMMON_REF` 和 workflow 里的 `SERVER_VERSION`。如果补丁打不上，构建会在 `git apply --check` 这一步失败，需要先 rebase 补丁。

## 许可证

AGPL-3.0，与 rustdesk-server 和补丁来源一致。
