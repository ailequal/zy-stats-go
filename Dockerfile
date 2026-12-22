# syntax=docker/dockerfile:1

# Build: cross-compile the static Go binary on the build platform.
# =================================================================
# golang:1.27-alpine (Go 1.27.5), multi-arch index digest pinned on 2026-12-22.
FROM --platform=$BUILDPLATFORM golang:1.27-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build

WORKDIR /src
ENV CGO_ENABLED=0

# Dependencies first, so the module download layer is reused until go.mod or
# go.sum change.
COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download

COPY cmd/ cmd/
COPY internal/ internal/

# TARGETOS/TARGETARCH come from buildx; VERSION and BUILD_DATE from the build
# command (`just docker-build` passes `git describe` and the commit date).
ARG TARGETOS
ARG TARGETARCH
ARG VERSION=dev
ARG BUILD_DATE=
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -trimpath -ldflags="-s -w -X main.version=${VERSION} -X main.buildDate=${BUILD_DATE}" -o /out/zy-stats-go ./cmd/zy-stats-go

# Production: static binary on distroless, non-root, no shell.
# ============================================================
# gcr.io/distroless/static-debian13:nonroot ships ca-certificates, tzdata and
# the nonroot user (uid 65532); multi-arch index digest pinned on 2026-12-22.
FROM gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5 AS prod

ARG VERSION=dev
ARG VCS_REF=unknown
ARG BUILD_DATE=
LABEL org.opencontainers.image.title="zy-stats-go" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.description="Fetch the Zyxel Nebula FWA505 signal stats from the CLI" \
      org.opencontainers.image.source="https://github.com/ailequal/zy-stats-go" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.licenses="MIT"

COPY --from=build /out/zy-stats-go /usr/local/bin/zy-stats-go

# /app holds the mounted .env and the logs directory (./logs:/app/logs in
# compose.prod.yaml). Log files roll over at midnight in the container's TZ.
WORKDIR /app
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/zy-stats-go"]
