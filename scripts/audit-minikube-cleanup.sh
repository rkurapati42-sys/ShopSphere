#!/usr/bin/env bash
# Read-only ShopSphere Minikube audit. This script never changes cluster resources.
set -Eeuo pipefail

PROFILE="${MINIKUBE_PROFILE:-shopsphere}"
NAMESPACE="${K8S_NAMESPACE:-shopsphere}"

if [[ "$#" -ne 0 ]]; then
  echo "This audit is read-only. Usage: bash scripts/audit-minikube-cleanup.sh" >&2
  exit 2
fi

need() { command -v "$1" >/dev/null 2>&1 || { echo "Missing command: $1" >&2; exit 1; }; }
need kubectl
need minikube

minikube status -p "$PROFILE" >/dev/null
kubectl config use-context "$PROFILE" >/dev/null

echo "========== WORKLOADS: $NAMESPACE =========="
kubectl get deployments,statefulsets,daemonsets,pods -n "$NAMESPACE" -o wide

echo
echo "========== SERVICES AND ENDPOINTS =========="
kubectl get services,endpoints,endpointslices -n "$NAMESPACE" -o wide

echo
echo "========== NETWORK POLICIES =========="
kubectl get networkpolicies -n "$NAMESPACE" -o wide

echo
echo "========== STORAGE: PRESERVE THESE =========="
kubectl get pvc -n "$NAMESPACE" || true
kubectl get pvc -n shopsphere-data || true
kubectl get pv

echo
echo "========== SECRET NAMES ONLY =========="
kubectl get secrets -n "$NAMESPACE"
kubectl get secrets -n shopsphere-data

echo
echo "========== HELM RELEASE =========="
helm list -n "$NAMESPACE" 2>/dev/null || true

echo
echo "READ-ONLY AUDIT COMPLETE: no workloads, policies, Secrets, namespaces, PVCs, PVs, or databases were changed."
echo "RabbitMQ and Search are active application dependencies; do not remove their network policies or persistent data."
