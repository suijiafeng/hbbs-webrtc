# hbbs-webrtc

在官方开源 [rustdesk-server](https://github.com/rustdesk/rustdesk-server) 的 `hbbs` 上添加 WebRTC 和原生 UDP 打洞信令后构建的 Docker 镜像，供 [rustdesk-web-client](https://github.com/suijiafeng/rustdesk-web-client) 的浏览器和网关使用。

- 补丁来源：`rustdesk-web-client/server-patches/hbbs`
- 补丁基于的源码版本：rustdesk-server `680b603`（1.1.17），hbb_common `69cea8d`
- `hbbr` 未做修改，镜像里一起提供，方便整套替换
- 镜像目录结构与官方 `rustdesk/rustdesk-server` 镜像相同（程序在 `/usr/bin`，数据在 `/root`），可以直接替换
- 支持 `linux/amd64`、`linux/arm64`

> 这不是 RustDesk 官方镜像。WebRTC 与原生 UDP 打洞分别由 `ENABLE_WEBRTC=Y` 和 `ENABLE_UDP_PUNCH=Y` 启用，两个开关相互独立，默认均关闭。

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

CI 先在固定版本的源码上运行 Rust 库测试。通过后，分别构建 amd64 和 arm64 镜像。拉取请求只做测试和构建。如果推送到 `main` 时最后一条提交说明包含 `[no-publish]`，工作流也会跳过镜像仓库登录和发布。其他触发构建的 `main` 推送和手动运行保留发布流程。

```sh
docker build --target test .
docker build -t hbbs-webrtc:local .
```

在固定版本的 rustdesk-server 源码树中，按 Dockerfile 顺序应用 WebRTC 和 UDP 补丁后，运行 `cargo test --locked --lib` 可检查独立开关、映射时效、容量回收、限流、回包校验和旧线路回归。

## 升级上游版本

修改 `Dockerfile` 里的 `RUSTDESK_SERVER_REF` / `HBB_COMMON_REF` 和 workflow 里的 `SERVER_VERSION`。如果补丁打不上，构建会在 `git apply --check` 这一步失败，需要先 rebase 补丁。

## 许可证

AGPL-3.0，与 rustdesk-server 和补丁来源一致。
