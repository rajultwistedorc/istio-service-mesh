#!/usr/bin/env bash
# Install Istio control plane and configure demo namespace.
# Usage: ./istio-install.sh [profile] [istio-version]
#   profile: default|demo|minimal|ambient (default: default)
#   istio-version: e.g. 1.24.2 (default: ISTIO_VERSION env or latest stable)

set -euo pipefail

PROFILE="${1:-default}"
ISTIO_VERSION="${2:-${ISTIO_VERSION:-1.24.2}}"
INSTALL_DIR="${INSTALL_DIR:-/tmp/istio-${ISTIO_VERSION}}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

log() { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
die() { log "ERROR: $*"; exit 1; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

require_cmd kubectl
require_cmd curl

if ! command -v istioctl >/dev/null 2>&1; then
  log "Downloading istioctl ${ISTIO_VERSION}..."
  curl -fsSL "https://github.com/istio/istio/releases/download/${ISTIO_VERSION}/istio-${ISTIO_VERSION}-linux-amd64.tar.gz" \
    | tar xz -C /tmp
  export PATH="/tmp/istio-${ISTIO_VERSION}/bin:${PATH}"
fi

istioctl version --remote=false >/dev/null 2>&1 || die "istioctl is not functional"

log "Installing Istio profile=${PROFILE} version=${ISTIO_VERSION}"
istioctl install -y \
  --set profile="${PROFILE}" \
  --set values.global.proxy.holdApplicationUntilProxyStarts=true \
  --set meshConfig.enableTracing=true \
  --set meshConfig.defaultConfig.tracing.zipkin.address=zipkin.istio-system.svc.cluster.local:9411 \
  --set meshConfig.accessLogFile=/dev/stdout \
  --set meshConfig.accessLogEncoding=JSON

log "Verifying control plane..."
kubectl wait --for=condition=Available deployment/istiod -n istio-system --timeout=300s
kubectl get pods -n istio-system

log "Applying namespaces and workloads..."
kubectl apply -f "${SCRIPT_DIR}/namespace.yml"
kubectl apply -f "${SCRIPT_DIR}/deployment.yml"
kubectl apply -f "${SCRIPT_DIR}/service.yml"

log "Applying traffic management..."
kubectl apply -f "${REPO_ROOT}/traffic-management/destination-rule.yml"
kubectl apply -f "${REPO_ROOT}/traffic-management/virtual-service.yml"
kubectl apply -f "${REPO_ROOT}/traffic-management/gateway.yml"

log "Applying security policies..."
kubectl apply -f "${REPO_ROOT}/security/peer-authentication.yml"
kubectl apply -f "${REPO_ROOT}/security/authorization-policy.yml"

log "Applying observability..."
kubectl apply -f "${REPO_ROOT}/observability/telemetry.yml"

log "Istio installation complete."
istioctl proxy-status 2>/dev/null || true
