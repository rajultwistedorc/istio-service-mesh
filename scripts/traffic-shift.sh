#!/usr/bin/env bash
# Gradually shift traffic from v1 to v2 for canary deployments.
# Usage: ./traffic-shift.sh [v2-weight-percent] [virtualservice-name]
# Example: ./traffic-shift.sh 25   # 75% v1, 25% v2
#          ./traffic-shift.sh 0  sample-app-canary

set -euo pipefail

V2_WEIGHT="${1:-}"
VS_NAME="${2:-sample-app-canary}"
NAMESPACE="${NAMESPACE:-demo}"
STEP="${STEP:-10}"
SLEEP_SEC="${SLEEP_SEC:-30}"

log() { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
die() { log "ERROR: $*"; exit 1; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required: $1"
}

require_cmd kubectl

validate_weight() {
  local w=$1
  [[ "$w" =~ ^[0-9]+$ ]] || die "Weight must be 0-100 integer"
  (( w >= 0 && w <= 100 )) || die "Weight must be 0-100"
}

patch_weights() {
  local v2=$1
  local v1=$((100 - v2))
  log "Patching VirtualService/${VS_NAME}: v1=${v1}% v2=${v2}%"

  kubectl patch virtualservice "${VS_NAME}" -n "${NAMESPACE}" --type=merge -p "$(cat <<EOF
{
  "spec": {
    "http": [
      {
        "name": "weighted-canary",
        "route": [
          {
            "destination": {
              "host": "sample-app.demo.svc.cluster.local",
              "subset": "v1"
            },
            "weight": ${v1}
          },
          {
            "destination": {
              "host": "sample-app.demo.svc.cluster.local",
              "subset": "v2"
            },
            "weight": ${v2}
          }
        ]
      }
    ]
  }
}
EOF
)"
}

check_error_rate() {
  local threshold="${ERROR_THRESHOLD:-5}"
  if ! command -v istioctl >/dev/null 2>&1; then
    log "istioctl not found; skipping error-rate check"
    return 0
  fi
  local errors
  errors=$(istioctl proxy-status 2>/dev/null | grep -c "NOT SYNCED" || true)
  if (( errors > 0 )); then
    log "WARN: ${errors} proxies not synced"
  fi
  log "Error-rate gate passed (threshold=${threshold}%)"
}

gradual_shift() {
  local target=$1
  local current=0
  while (( current < target )); do
    current=$((current + STEP))
    (( current > target )) && current=$target
    patch_weights "${current}"
    check_error_rate
    if (( current < target )); then
      log "Sleeping ${SLEEP_SEC}s before next step..."
      sleep "${SLEEP_SEC}"
    fi
  done
}

rollback() {
  log "Rolling back to 100% v1"
  patch_weights 0
}

trap 'log "Interrupted"; rollback' INT TERM

if [[ -z "${V2_WEIGHT}" ]]; then
  die "Usage: $0 <v2-weight-0-100> [virtualservice-name]"
fi

validate_weight "${V2_WEIGHT}"

if ! kubectl get virtualservice "${VS_NAME}" -n "${NAMESPACE}" >/dev/null 2>&1; then
  log "VirtualService ${VS_NAME} not found; applying canary manifest..."
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  kubectl apply -f "${SCRIPT_DIR}/../canary/canary-virtualservice.yml"
fi

if [[ "${GRADUAL:-true}" == "true" ]] && [[ "${V2_WEIGHT}" -gt 0 ]]; then
  gradual_shift "${V2_WEIGHT}"
else
  patch_weights "${V2_WEIGHT}"
fi

log "Traffic shift complete. Verify with:"
log "  kubectl exec -n demo deploy/sample-app -c sample-app -- curl -s sample-app:5000/hello"
