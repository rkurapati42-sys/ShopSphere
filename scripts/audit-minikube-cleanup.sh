#!/usr/bin/env bash
# Read-only Minikube cleanup audit. --apply only pauses RabbitMQ/Search and
# removes obsolete RabbitMQ/Search NetworkPolicies; it never deletes data.
set -Eeuo pipefail

PROFILE="${MINIKUBE_PROFILE:-shopsphere}"
NAMESPACE="${K8S_NAMESPACE:-shopsphere}"
APPLY=false

if [[ "${1:-}" == "--apply" ]]; then
  APPLY=true
elif [[ "${1:-}" != "" ]]; then
  echo "Usage: $0 [--apply]" >&2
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
kubectl describe networkpolicies -n "$NAMESPACE"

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
echo "========== SEARCH/RABBITMQ CLEANUP CANDIDATES =========="
kubectl get deployment search-service -n "$NAMESPACE" 2>/dev/null || true
kubectl get statefulset rabbitmq -n "$NAMESPACE" 2>/dev/null || true
kubectl get networkpolicy product-to-rabbitmq ingress-controller-to-search search-db-bootstrap-to-postgres -n "$NAMESPACE" 2>/dev/null || true

if [[ "$APPLY" != true ]]; then
  cat <<'EOF'

AUDIT ONLY: no resources were changed.
Review the candidates above. To pause Search/RabbitMQ and remove only their
obsolete network-policy allowances, rerun this script with --apply.
EOF
  exit 0
fi

echo
echo "This action will:"
echo "  - Scale search-service Deployment to zero, if it exists."
echo "  - Scale rabbitmq StatefulSet to zero, if it exists."
echo "  - Delete only product-to-rabbitmq, ingress-controller-to-search,"
echo "    and search-db-bootstrap-to-postgres NetworkPolicies, if present."
echo "It will NOT delete PVCs, PVs, databases, Secrets, namespaces, or Services."
read -r -p "Type PAUSE-SHOPSPHERE to continue: " confirmation
[[ "$confirmation" == "PAUSE-SHOPSPHERE" ]] || { echo "Cancelled."; exit 0; }

if kubectl get deployment search-service -n "$NAMESPACE" >/dev/null 2>&1; then
  kubectl scale deployment/search-service -n "$NAMESPACE" --replicas=0
fi

if kubectl get statefulset rabbitmq -n "$NAMESPACE" >/dev/null 2>&1; then
  kubectl scale statefulset/rabbitmq -n "$NAMESPACE" --replicas=0
fi

kubectl delete networkpolicy product-to-rabbitmq ingress-controller-to-search search-db-bootstrap-to-postgres \
  -n "$NAMESPACE" --ignore-not-found

echo
echo "Pause/cleanup actions completed. Persistent data and PVCs were not deleted."
kubectl get deployments,statefulsets,pods,services -n "$NAMESPACE" -o wide
