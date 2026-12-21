# syntax=docker/dockerfile:1
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd ./cmd
COPY internal ./internal
COPY LICENSE ./LICENSE
COPY scripts/go-notices.sh /tmp/go-notices.sh
RUN sh /tmp/go-notices.sh
ARG TARGETOS
ARG TARGETARCH
ARG VERSION=dev
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -trimpath -ldflags="-s -w -X main.version=$VERSION" -o /snapshot-buddy ./cmd/snapshot-buddy

FROM build AS test-build
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go test -c -o /buddy-test ./internal/buddy

FROM alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS runtime
RUN apk add --no-cache ca-certificates ffmpeg tzdata \
    && addgroup -g 10001 buddy \
    && adduser -D -u 10001 -G buddy buddy \
    && mkdir -p /data /config \
    && chown buddy:buddy /data
COPY --from=build /snapshot-buddy /usr/local/bin/snapshot-buddy
COPY --from=build /notices /usr/share/licenses/snapshot-buddy
COPY LICENSE THIRD_PARTY.md /usr/share/licenses/snapshot-buddy/
COPY licenses /usr/share/licenses/snapshot-buddy/licenses
USER 10001:10001
EXPOSE 8080/tcp 8514/udp
VOLUME ["/data"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["snapshot-buddy", "-healthcheck"]
ENTRYPOINT ["snapshot-buddy"]

# Exercise the exact runtime libraries without shipping tests in the release.
FROM runtime AS test
COPY --from=test-build /buddy-test /usr/local/bin/buddy-test
ENV REQUIRE_FFMPEG=1
HEALTHCHECK NONE
ENTRYPOINT ["buddy-test"]

FROM runtime AS release
