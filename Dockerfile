# syntax=docker/dockerfile:1.7
# Patched hbbs (WebRTC and native UDP signaling) + stock hbbr, laid out exactly like the official
# rustdesk/rustdesk-server image: binaries in /usr/bin, data in /root.

ARG RUST_VERSION=1
FROM rust:${RUST_VERSION}-alpine AS patched

RUN apk add --no-cache git build-base perl openssl-dev openssl-libs-static pkgconfig

# Patch base. Change both together only after re-validating the patches.
ARG RUSTDESK_SERVER_REF=27dc6db47ff64aa03e8cfafdefcae7bb5ecd2441
ARG HBB_COMMON_REF=69cea8dafee147848ae88702029f4bf7df7224c3

WORKDIR /src
RUN git clone https://github.com/rustdesk/rustdesk-server.git . \
 && git checkout --quiet "${RUSTDESK_SERVER_REF}" \
 && git submodule update --init --recursive \
 && test "$(git -C libs/hbb_common rev-parse HEAD)" = "${HBB_COMMON_REF}"

COPY patches/ /patches/
RUN git apply --check /patches/hbbs-webrtc.patch \
 && git -C libs/hbb_common apply --check /patches/hbb-common-webrtc.patch \
 && git apply /patches/hbbs-webrtc.patch \
 && git -C libs/hbb_common apply /patches/hbb-common-webrtc.patch \
 && git apply --check /patches/udp-punch.patch \
 && git apply /patches/udp-punch.patch

ENV OPENSSL_STATIC=1 \
    OPENSSL_LIB_DIR=/usr/lib \
    OPENSSL_INCLUDE_DIR=/usr/include \
    CARGO_NET_GIT_FETCH_WITH_CLI=true

# CI checks the same pinned source and patches before either release build.
FROM patched AS test
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/usr/local/cargo/git \
    --mount=type=cache,target=/src/target,sharing=locked \
    CARGO_PROFILE_TEST_DEBUG=0 cargo test --locked --lib --bin hbbr

FROM patched AS build
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/usr/local/cargo/git \
    --mount=type=cache,target=/src/target,sharing=locked \
    cargo build --locked --release --bin hbbs --bin hbbr \
 && mkdir -p /out \
 && cp target/release/hbbs target/release/hbbr /out/ \
 && strip /out/hbbs /out/hbbr

# Fail the build if the binaries are not fully static (scratch has no libc).
RUN ! ldd /out/hbbs 2>&1 | grep -q '=>'

FROM scratch
COPY --from=build /out/hbbs /usr/bin/hbbs
COPY --from=build /out/hbbr /usr/bin/hbbr
WORKDIR /root
ENV HOME=/root
EXPOSE 21115 21116 21116/udp 21117 21118 21119
