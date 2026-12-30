ARG GOLANGCI_LINT_IMAGE=golangci/golangci-lint:v2.15.0-alpine@sha256:2ba875b990f1d8501ad4ec19be1ea0701e316ec3a4b764f7b129f62f01318bbf

FROM --platform=$BUILDPLATFORM ${GOLANGCI_LINT_IMAGE} AS linter

FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine3.25 AS builder

ARG GOPROXY=https://proxy.golang.org,direct
ARG GOSUMDB=sum.golang.org

WORKDIR /workspace

# Copy the Go Modules manifests
COPY  go.mod go.mod
COPY  go.sum  go.sum

RUN go mod download

# Copy the go source
COPY adapter/ adapter/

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
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -o /build/_output/bin/qubership-clickhouse-dbaas-adapter -gcflags all=-trimpath=${GOPATH} -asmflags all=-trimpath=${GOPATH} ./adapter

FROM alpine:3.25

ENV ADAPTER=/usr/local/bin/qubership-clickhouse-dbaas-adapter \
    USER_UID=1001

# install dbaas binary
COPY --from=builder build/_output/bin/qubership-clickhouse-dbaas-adapter ${ADAPTER}
COPY build/bin /usr/local/bin

# Ensure entrypoint has execute permissions 
RUN chmod +x /usr/local/bin/entrypoint

ENTRYPOINT ["/usr/local/bin/entrypoint"]

USER ${USER_UID}