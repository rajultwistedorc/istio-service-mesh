#!/usr/bin/env bash
# Chaos / fault-injection tests against sample-app via Istio VirtualService.
# Usage: ./chaos-test.sh [delay|abort|timeout|reset]
# Requires: kubectl, curl (optional: hey for load)

set -euo pipefail

FAULT_TYPE="${1:-delay}"
NAMESPACE="${NAMESPACE:-demo}"
VS_NAME="${VS_NAME:-sample-app}"
TARGET_HOST="${TARGET_HOST:-sample-app.demo.svc.cluster.local}"
DURATION="${DURATION:-60}"
REQUESTS="${REQUESTS:-50}"

log() { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
die() { log "ERROR: $*"; exit 1; }

require_cmd kubectl

backup_vs() {
  kubectl get virtualservice "${VS_NAME}" -n "${NAMESPACE}" -o yaml > "/tmp/${VS_NAME}-backup.yaml"
  log "Backed up VirtualService to /tmp/${VS_NAME}-backup.yaml"
}

restore_vs() {
  if [[ -f "/tmp/${VS_NAME}-backup.yaml" ]]; then
    kubectl apply -f "/tmp/${VS_NAME}-backup.yaml"
    log "Restored VirtualService from backup"
  fi
}

trap restore_vs EXIT

apply_fault() {
  case "${FAULT_TYPE}" in
    delay)
      kubectl patch virtualservice "${VS_NAME}" -n "${NAMESPACE}" --type=merge -p '{
        "spec": {
          "http": [{
            "fault": {
              "delay": {
                "percentage": { "value": 100 },
                "fixedDelay": "5s"
              }
            },
            "route": [{
              "destination": {
                "host": "sample-app.demo.svc.cluster.local",
                "subset": "v1"
              }
            }]
          }]
        }
      }'
      log "Applied 100% 5s delay fault"
      ;;
    abort)
      kubectl patch virtualservice "${VS_NAME}" -n "${NAMESPACE}" --type=merge -p '{
        "spec": {
          "http": [{
            "fault": {
              "abort": {
                "percentage": { "value": 50 },
                "httpStatus": 503
              }
            },
            "route": [{
              "destination": {
                "host": "sample-app.demo.svc.cluster.local",
                "subset": "v1"
              }
            }]
          }]
        }
      }'
      log "Applied 50% HTTP 503 abort fault"
      ;;
    timeout)
      kubectl patch virtualservice "${VS_NAME}" -n "${NAMESPACE}" --type=merge -p '{
        "spec": {
          "http": [{
            "timeout": "1ms",
            "route": [{
              "destination": {
                "host": "sample-app.demo.svc.cluster.local",
                "subset": "v1"
              }
            }]
          }]
        }
      }'
      log "Applied 1ms timeout (expect failures)"
      ;;
    reset)
      restore_vs
      trap - EXIT
      log "Fault injection cleared"
      exit 0
      ;;
    *)
      die "Unknown fault type: ${FAULT_TYPE}. Use: delay|abort|timeout|reset"
      ;;
  esac
}

run_load() {
  local pod
  pod=$(kubectl get pod -n "${NAMESPACE}" -l app=sample-app,version=v1 -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
  if [[ -z "${pod}" ]]; then
    log "No sample-app pod found; skipping load test"
    return
  fi

  log "Sending ${REQUESTS} requests over ${DURATION}s from pod ${pod}..."
  local ok=0 fail=0 i
  for (( i = 1; i <= REQUESTS; i++ )); do
    if kubectl exec -n "${NAMESPACE}" "${pod}" -c sample-app -- \
      curl -sf --max-time 10 "http://${TARGET_HOST}:5000/hello" >/dev/null 2>&1; then
      ((ok++)) || true
    else
      ((fail++)) || true
    fi
    sleep $((DURATION / REQUESTS))
  done
  log "Results: success=${ok} failure=${fail} (fault=${FAULT_TYPE})"
}

backup_vs
apply_fault
sleep 3
run_load
log "Chaos test finished. VirtualService will restore on exit."
