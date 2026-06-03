# Istio Service Mesh — Makefile
# Requires: kubectl, curl; optional: istioctl, kubeconform, yamllint, shellcheck

SHELL := /bin/bash
ISTIO_VERSION ?= 1.24.2
ISTIO_PROFILE ?= default
NAMESPACE ?= demo
V2_WEIGHT ?= 10

.PHONY: help install apply apply-all canary shift chaos validate lint clean uninstall

help:
	@echo "Targets:"
	@echo "  install     - Install Istio and apply base manifests"
	@echo "  apply       - Apply core K8s manifests"
	@echo "  apply-all   - Apply traffic, security, observability, canary"
	@echo "  canary      - Deploy v2 and enable canary routing"
	@echo "  shift       - Shift traffic (V2_WEIGHT=$(V2_WEIGHT)%)"
	@echo "  chaos       - Run fault injection (TYPE=delay|abort|timeout)"
	@echo "  validate    - kubeconform + yamllint"
	@echo "  lint        - yamllint + shellcheck"
	@echo "  clean       - Remove demo workloads (keeps Istio)"
	@echo "  uninstall   - Remove demo resources and Istio"

install:
	chmod +x manifests/istio-install.sh scripts/*.sh
	ISTIO_VERSION=$(ISTIO_VERSION) ./manifests/istio-install.sh $(ISTIO_PROFILE) $(ISTIO_VERSION)

apply:
	kubectl apply -f manifests/namespace.yml
	kubectl apply -f manifests/deployment.yml
	kubectl apply -f manifests/service.yml

apply-all: apply
	kubectl apply -f traffic-management/
	kubectl apply -f security/
	kubectl apply -f observability/

canary:
	kubectl apply -f canary/canary-deployment.yml
	kubectl apply -f canary/canary-virtualservice.yml
	kubectl rollout status deployment/sample-app-v2 -n $(NAMESPACE) --timeout=120s

shift:
	chmod +x scripts/traffic-shift.sh
	./scripts/traffic-shift.sh $(V2_WEIGHT)

chaos:
	chmod +x scripts/chaos-test.sh
	./scripts/chaos-test.sh $(or $(TYPE),delay)

validate:
	@command -v kubeconform >/dev/null || (echo "Install kubeconform"; exit 1)
	kubeconform -summary -ignore-missing-schemas \
		manifests/namespace.yml manifests/deployment.yml manifests/service.yml
	kubeconform -summary -ignore-missing-schemas traffic-management/ canary/ security/ observability/

lint:
	@command -v yamllint >/dev/null && yamllint -d relaxed manifests/ traffic-management/ canary/ security/ observability/ || true
	@command -v shellcheck >/dev/null && shellcheck manifests/istio-install.sh scripts/*.sh || true

clean:
	kubectl delete -f canary/ --ignore-not-found
	kubectl delete -f observability/ --ignore-not-found
	kubectl delete -f security/ --ignore-not-found
	kubectl delete -f traffic-management/ --ignore-not-found
	kubectl delete -f manifests/deployment.yml -f manifests/service.yml --ignore-not-found

uninstall: clean
	istioctl uninstall --purge -y || true
	kubectl delete namespace demo istio-system --ignore-not-found --wait=false

status:
	@kubectl get pods,svc -n $(NAMESPACE)
	@istioctl proxy-status 2>/dev/null || true
	@kubectl get virtualservice,destinationrule,gateway -n $(NAMESPACE) 2>/dev/null || true
