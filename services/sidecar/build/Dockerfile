ARG GOLANGCI_LINT_IMAGE=golangci/golangci-lint:v2.15.0-alpine@sha256:2ba875b990f1d8501ad4ec19be1ea0701e316ec3a4b764f7b129f62f01318bbf

FROM --platform=$BUILDPLATFORM ${GOLANGCI_LINT_IMAGE} AS linter

FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine3.25 AS builder

ARG GOPROXY=https://proxy.golang.org,direct
ARG GOSUMDB=off

WORKDIR /workspace

# Copy the Go Modules manifests
COPY go.mod go.mod
COPY go.sum go.sum

RUN go mod download

COPY pkg/ pkg/
COPY cmd/ cmd/

RUN go mod tidy

COPY --from=linter /usr/bin/golangci-lint /go/bin/golangci-lint

# Check Go formatting
RUN set -e; \
    files="$(gofmt -l -s .)"; \
    if [ -n "$files" ]; then \
        echo "Go files requiring formatting:"; \
        echo "$files"; \
        exit 1; \
    fi

# Verify and test
RUN CGO_ENABLED=0 go vet ./... && \
    CGO_ENABLED=0 go test -v ./... && \
    CGO_ENABLED=0 golangci-lint run --no-config --timeout=10m ./...

# Build
ARG TARGETOS TARGETARCH
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -o /build/_output/bin/qubership-clickhouse-backup-sidecar -gcflags all=-trimpath=${GOPATH} -asmflags all=-trimpath=${GOPATH} ./cmd/main.go

FROM alpine:3.25

ARG APK_REPO=https://dl-cdn.alpinelinux.org/alpine

ENV SIDECAR=/usr/local/bin/qubership-clickhouse-backup-sidecar \
    USER_UID=1001

COPY --from=builder build/_output/bin/qubership-clickhouse-backup-sidecar ${SIDECAR}
COPY build/bin /usr/local/bin

RUN chmod -R 755 /usr/local/bin/ && \
    echo "${APK_REPO%/}/v3.20/main/" > /etc/apk/repositories && \
    echo "${APK_REPO%/}/v3.20/community/" >> /etc/apk/repositories && \
    apk add --upgrade --no-cache rsync

USER ${USER_UID}

ENTRYPOINT ["/usr/local/bin/entrypoint"]