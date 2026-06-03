# Istio Service Mesh

Production-oriented Kubernetes and Istio manifests for a sample workload with traffic management, canary releases, mTLS security, authorization, and observability.

## Architecture

```text
                    ┌─────────────────────┐
                    │  Istio Ingress GW   │
                    │  (Gateway + TLS)    │
                    └──────────┬──────────┘
                               │
                    ┌──────────▼──────────┐
                    │   VirtualService    │
                    │  (weights v1/v2)    │
                    └──────────┬──────────┘
                               │
              ┌────────────────┼────────────────┐
              │                │                │
       ┌──────▼──────┐  ┌──────▼──────┐  DestinationRule
       │ sample-app  │  │ sample-app  │  (subsets, outlier
       │     v1      │  │     v2      │   detection, pools)
       └─────────────┘  └─────────────┘
              PeerAuthentication (STRICT mTLS)
              AuthorizationPolicy (deny-by-default)
              Telemetry (metrics, traces, access logs)
```

## Prerequisites

- Kubernetes 1.27+ cluster
- `kubectl` configured for your cluster
- `curl` (install script downloads `istioctl` if missing)
- Optional: `make`, `kubeconform`, `yamllint`, `shellcheck`

## Quick start

```bash
# Install Istio + apply all base resources
make install

# Or step by step
chmod +x manifests/istio-install.sh scripts/*.sh
./manifests/istio-install.sh default 1.24.2
make apply-all
```

## Canary deployment

```bash
make canary
make shift V2_WEIGHT=25    # 75% v1, 25% v2
./scripts/traffic-shift.sh 50 sample-app-canary
```

Gradual shift (default): set `GRADUAL=true`, `STEP=10`, `SLEEP_SEC=30`.

## Chaos / fault injection

```bash
make chaos TYPE=delay
make chaos TYPE=abort
./scripts/chaos-test.sh reset
```

Faults patch `VirtualService/sample-app` and restore from backup on exit.

## Directory layout

| Path | Description |
|------|-------------|
| `manifests/` | Namespace, Deployment, Service, Istio install script |
| `traffic-management/` | Gateway, VirtualService, DestinationRule |
| `canary/` | v2 Deployment and canary VirtualService |
| `security/` | PeerAuthentication (mTLS), AuthorizationPolicy |
| `observability/` | Telemetry (metrics, tracing, access logs) |
| `scripts/` | Traffic shift and chaos testing |
| `.github/workflows/` | CI: yamllint, kubeconform, ShellCheck |

## Configuration

| Variable | Default | Description |
|----------|---------|-------------|
| `ISTIO_VERSION` | `1.24.2` | Istio release to install |
| `ISTIO_PROFILE` | `default` | `istioctl` profile |
| `NAMESPACE` | `demo` | Application namespace |
| `V2_WEIGHT` | `10` | Canary weight for `make shift` |

Update `sample-app.example.com` and `credentialName: sample-app-tls` in `traffic-management/gateway.yml` for your environment.

## Security model

- **mTLS**: `STRICT` in `demo`; ingress gateway uses `PERMISSIVE` with port-level `STRICT` on 443
- **Authorization**: deny traffic from outside `demo`/`istio-system`; allow defined paths and service accounts

## Observability

- Prometheus metrics via Istio Telemetry API
- Zipkin tracing (10% mesh-wide, 100% for `sample-app` pods)
- Access logs for 4xx+ responses and `/hello` paths

Install Zipkin in `istio-system` or adjust `meshConfig` tracing address in `istio-install.sh`.

## CI

GitHub Actions workflow validates YAML, runs ShellCheck on scripts, and kubeconform on manifests.

## Cleanup

```bash
make clean      # Remove demo workloads
make uninstall  # Purge Istio and namespaces
```

## License

MIT — use and adapt freely for learning and production patterns.
