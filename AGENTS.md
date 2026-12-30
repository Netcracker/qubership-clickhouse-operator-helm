# AGENTS.md

ClickHouse Operator providing ClickHouse as a service on Kubernetes and OpenShift.

## Repository Layout

- `services/site-manager` — Backup scheduler + HTTP server; gocron and K8s controller-runtime.
- `services/backup-orchestrator` — CLI for backup/restore/delete ops; flag-based actions.
- `services/dbaas-adapter` — DBaaS API server (Fiber); four adapter modes: `basic/`, `cluster/`, `declarative/`, `initial/`.
- `services/sidecar` — Minimal backup transfer server on port 7172.
- `services/secret-monitor` — K8s informer watcher; reconciles secrets and credentials.
- `services/hook` — Post-deployment hook that calls `handler.UnlockSecret()`.
- `services/pvc-cleanup` — Persistent volume cleanup utility.
- `helm/clickhouse/` — Main Helm chart; includes CRDs, operator deployment, cluster configs, hooks.
- `helm/clickhouse-services/` — Supplementary services chart.
- `integration-tests/` — Python/Robot Framework test suite and Docker image context.
- `docker-transfer/`, `243/`, `258/`, `269/` — Docker image contexts.
- `docs/` — User-facing documentation.
- `agent-packages/` — Agent automation packages.

## Service Code Organization

Each service under `services/<name>/` has:
- `Makefile` — Key targets:
  - `make deps` — Run `go mod tidy`
  - `make fmt` — Run `gofmt -l -s -w .`
  - `make compile` — Build binary to `build/_output/bin/`
  - `make docker-build` — Build Docker image (TAG_ENV=local by default)
  - `make docker-push` — **Pushes Docker image to registry**
  - `make clean` — Remove `build/_output/`
  - `make local` — Run fmt, deps, compile, docker-build
  - `make sandbox-build` — Run deps and docker-build
  - `make all` — **Run sandbox-build then docker-push (pushes image)**
  - `make update` — Run `go get -u ./...`
  - Do not run `make all` or `make docker-push` without explicit user permission.
- `go.mod`, `go.sum` — See `go.mod` for each service's Go version and dependencies.
- `cmd/main.go` or `adapter/main.go` — Entry point. (`dbaas-adapter` uses `adapter/main.go`; other services use `cmd/main.go`)

Common dependencies: `go.uber.org/zap` (logging), `k8s.io/client-go`, `sigs.k8s.io/controller-runtime`.

## Helm Chart Organization

### ClickHouse Chart (`helm/clickhouse/`)

Standard Helm structure:
- `Chart.yaml` — Chart metadata and versions.
- `values.yaml` — Default parameters; must have sensible defaults for all new keys.
- `values.schema.json` — JSON schema for values validation; must be updated when new keys are added.
- `templates/` — Kubernetes manifests rendered from values.
  - `_helpers.tpl` — Shared template functions for labels, annotations, security contexts.
- `crds/` — ClickHouseInstallation CRD. File: `crd.yaml` (vendored from upstream Altinity; update only with operator version upgrades).
- `monitoring/` — Pre-built Grafana dashboards: `clickhouse_grafana_dashboard.json`, `clickhouse_performance_grafana_dashboard.json`.

### Services Chart (`helm/clickhouse-services/`)

Standard Helm structure:
- `Chart.yaml` — Chart metadata and versions.
- `values.yaml` — Default parameters; must have sensible defaults for all new keys.
- `values.schema.json` — JSON schema for values validation; must be updated when new keys are added.
- `templates/` — Kubernetes manifests rendered from values.
  - `_helpers.tpl` — Shared template functions for labels, annotations, security contexts.

## Build Triggers and Pass Conditions

### Service Dependencies (`services/*/go.mod`, `services/*/go.sum`)

```sh
cd services/<service-name>
make deps
```

Pass: Exit 0; `go.mod` and `go.sum` consistent.

### Service Code (`services/**/*.go`)

```sh
cd services/<service-name>
make fmt && make compile
```

Pass: Exit 0; binary in `build/_output/bin/`. `make fmt` runs `gofmt -l -s -w .` which rewrites files; review the diff for formatting changes.

### Services with Tests

Services with unit tests:
- `services/dbaas-adapter` — Tests in `adapter/basic/` and `adapter/declarative/`; run via `make test`.
- `services/site-manager` — Tests in `pkg/scheduler/`; run via `make test`.

```sh
cd services/dbaas-adapter
make test
```

Or for site-manager:

```sh
cd services/site-manager
make test
```

Pass: All tests pass; exit 0.

### Helm Charts (`helm/clickhouse/**`, `helm/clickhouse-services/**`)

```sh
helm lint helm/clickhouse
helm lint helm/clickhouse-services
helm template test helm/clickhouse
helm template test helm/clickhouse-services
```

Pass: All commands exit 0; no Helm lint errors; review any warnings; templates render successfully.

Each chart also has `value-profiles/values-*.yaml` files. The Helm precheck renders and validates
every profile, so add or update a profile when a change adds a new rendering path. To run only the
precheck:

```sh
docker run --rm \
  -e HELM_TEMPLATE_EXTRA_ARGS="--api-versions gateway.networking.k8s.io/v1 --api-versions networking.k8s.io/v1 --api-versions dbaas.netcracker.com/v1/PhysicalDatabase" \
  -v "$(pwd):/workspace:ro" -w /workspace ghcr.io/netcracker/helm-precheck:main
```

The `dr` scheme of `helm/clickhouse` has no profile: it does not pass CRD schema validation yet.

## Local CI

Before reporting any change as completed, run the local CI pipeline from the repository root:

```sh
act workflow_dispatch
```

To build all configured components:

```sh
act workflow_dispatch --env LOCAL_BUILD_ALL=true
```

- Pass: the workflow exits with code `0`.
- Fail: any precheck or build step fails.
- If local CI cannot run, report the blocker explicitly.
- Do not report verification as successful if local CI fails or is skipped.
- Do not publish images during local verification: no `make all`, `make docker-push` or `docker push`.

`act` requires Docker. `.actrc` limits the run to the `build` job in `.github/workflows/build.yaml`
and the prechecks that job depends on. Without `LOCAL_BUILD_ALL=true`, only components with changes
relative to `origin/main` are built (all of them if `.github/build-config.cfg` changed). Images are
built for `linux/amd64`, loaded into the local Docker daemon with the `:local` tag, and not pushed.

To use package mirrors, pass `LOCAL_BUILD_ARGS` with the names of the variables to forward:

```sh
act workflow_dispatch --env LOCAL_BUILD_ARGS=GOPROXY --env GOPROXY=https://goproxy.example.com
```

## Compatibility Rules

All changes MUST preserve backward compatibility unless an explicit breaking change is approved.

### Helm Charts

Applies to:
- `helm/clickhouse/`
- `helm/clickhouse-services/`

#### Helm Values (`helm/clickhouse/values.yaml`, `helm/clickhouse-services/values.yaml`)

- Every new parameter MUST have a default; never break existing values files.
- Never rename or remove keys; breaking changes require explicit user approval and ticket.
- Document any migration path for users.
- When deprecating a key: keep the old key functional, add the new key alongside, and document the transition. Document both keys in values.yaml with comments explaining the deprecation path.

### ClickHouseInstallation CRD (`helm/clickhouse/crds/crd.yaml`)

- CRD at `helm/clickhouse/crds/crd.yaml` is sourced from the upstream Altinity ClickHouse Operator and should remain aligned with the corresponding operator release. Update it only as part of an operator version upgrade. Do not modify it independently without an explicit requirement.
- When updating the operator version, verify compatibility with existing ClickHouseInstallation (CHI) resources using current production values. Run `helm template test helm/clickhouse --include-crds` to include the CRD in the rendered output for review. Note that Helm template rendering alone does not validate existing CR instances against the CRD schema.

### Docker Image Push Rules

Never run `make all`, `make docker-push`, or push to any registry unless the user explicitly asks. All services and images are registered in [`.github/build-config.cfg`](.github/build-config.cfg); do not add new image contexts without updating this file. Confirm destination registry and tag first; then ask permission before pushing.

## Key Architecture and Development Patterns

### Docker and CI/CD

- `make docker-build` — Build images locally.
- `make docker-push` — Push images to the configured registry (see Docker Image Push Rules).

Helm charts maintain independent chart versions. Docker image tags are managed by the CI/CD build and release workflows.

Automated workflows under `.github/workflows/`:
- **build.yaml** — Runs Helm prechecks, then builds Docker images, using the reusable workflows from `Netcracker/platform-ci-toolkit`; triggered on releases, pushes to `main`, pull requests, and manual dispatch. Supports `amd64` and `arm64`. Registry: `ghcr.io/netcracker`.
- **run_tests.yaml** — Runs integration tests after build.yaml completes; triggered on PR and push to `main`.
- **helm-charts-release.yaml** — Manually triggered; releases Helm charts with version input.
- **license.yaml** — Auto-adds license headers to Go, Shell, Python files on push to `main`; creates PR.
- **run_nightly_tests.yaml** — Scheduled nightly integration test runs.
- **clean.yaml** — Cleanup workflow for image registry.
- **renovate-approve.yaml** — Auto-approves Renovate dependency updates.
- **apm-package-update.yml** — APM package synchronization.

### Go Dependencies
- **Private Go modules:** Go services use `GOPRIVATE` for private modules hosted under `github.com/Netcracker`. Preserve the existing configuration when modifying dependencies.

### Dockerfile Conventions
- Go service images use multi-stage builds with an Alpine-based Go builder stage and a minimal runtime stage. Follow the existing Dockerfile pattern.
- The Go builder stage runs `gofmt`, `go vet`, `go test` and `golangci-lint` before compiling; any failure fails the image build.
- `integration-tests/Dockerfile` runs `flake8` in a separate stage.
- `243/`, `258/`, `269/` and `docker-transfer/` only package existing images, scripts or Helm charts. They compile nothing, so they are intentionally single-stage.
- Mirror build arguments default to public sources: `GOPROXY`, `GOSUMDB`, `GOLANGCI_LINT_IMAGE`, `APK_REPO`, `PIP_INDEX_URL`.

### TLS Configuration
- Services running in Kubernetes read CA certificates from `/tls/ca.crt`. Preserve this path and the existing TLS configuration when modifying certificate handling.

### Backup Orchestrator Configuration
- The backup-orchestrator uses `build/backup-daemon.conf` for runtime configuration. Preserve its expected format and configuration handling.

## Commit Message Format

```
<type>: [<ticket-number>] <message>

- <change 1>
- <change 2>
```

Types: `fix`, `feat`, `chore`, `chore(deps)`, `refactor`, `docs`, `build`, `config`.

Examples:
- `fix: [CPCAP-9012] resolve backup lock contention`
- `chore(deps): [CPCAP-9012] bump kubernetes dependencies to v0.35.1`
- `docs: [CPCAP-9012] update AGENTS.md`

**Always ask the user for the ticket number before creating any commit.** Never infer or guess the ticket.
Confirm the ticket number with the user, then proceed.
