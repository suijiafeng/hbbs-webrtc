# hbbs-webrtc

在官方开源 [rustdesk-server](https://github.com/rustdesk/rustdesk-server) 的 `hbbs` 上打 WebRTC 信令补丁后构建的 Docker 镜像，供 [rustdesk-web-client](https://github.com/suijiafeng/rustdesk-web-client) 的浏览器直连使用。

- 补丁来源：`rustdesk-web-client/server-patches/hbbs`
- 补丁基于的源码版本：rustdesk-server `680b603`（1.1.17），hbb_common `69cea8d`
- `hbbr` 未做修改，镜像里一起提供，方便整套替换
- 镜像目录结构与官方 `rustdesk/rustdesk-server` 镜像相同（程序在 `/usr/bin`，数据在 `/root`），可以直接替换
- 支持 `linux/amd64`、`linux/arm64`

> 这不是 RustDesk 官方镜像。不设置 `ENABLE_WEBRTC=Y` 时，行为与原版一致。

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

## 回退

把 `image:` 改回 `rustdesk/rustdesk-server:latest`（或者去掉 `ENABLE_WEBRTC`），再执行 `docker compose up -d`。补丁不修改数据库结构，也不重新生成密钥。

## 本地构建

```sh
docker build -t hbbs-webrtc:local .
```

## 升级上游版本

修改 `Dockerfile` 里的 `RUSTDESK_SERVER_REF` / `HBB_COMMON_REF` 和 workflow 里的 `SERVER_VERSION`。如果补丁打不上，构建会在 `git apply --check` 这一步失败，需要先 rebase 补丁。

## 许可证

AGPL-3.0，与 rustdesk-server 和补丁来源一致。
