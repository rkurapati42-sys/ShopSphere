#!/usr/bin/env bash
# Production-style, guarded deployment workflow for the existing ShopSphere Minikube cluster.
# This is a learning/staging profile, not a claim of production HA.
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PROFILE="${MINIKUBE_PROFILE:-shopsphere}"
NAMESPACE="${K8S_NAMESPACE:-shopsphere}"
DATA_NAMESPACE="${K8S_DATA_NAMESPACE:-shopsphere-data}"
TIMEOUT="${ROLLOUT_TIMEOUT:-360s}"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"; }

for cmd in docker minikube kubectl python3 npm curl git; do need "$cmd"; done

[[ -f .env ]] || die "Missing .env. Generate local credentials with the repository setup instructions; values will not be displayed."
[[ -f scripts/deploy-minikube-all.sh ]] || die "Missing scripts/deploy-minikube-all.sh."
[[ -f scripts/deploy-minikube-frontend.sh ]] || die "Missing scripts/deploy-minikube-frontend.sh."
[[ -f infrastructure/kubernetes/availability/pod-disruption-budgets.yaml ]] || die "Missing availability policy manifest."

log "Preflight: validate scripts and the existing Minikube cluster"
bash -n scripts/deploy-minikube-all.sh
bash -n scripts/deploy-minikube-frontend.sh
minikube status -p "$PROFILE" >/dev/null || die "Minikube profile '$PROFILE' is not running."

CURRENT_CONTEXT="$(kubectl config current-context)"
[[ "$CURRENT_CONTEXT" == "$PROFILE" ]] || die "kubectl context is '$CURRENT_CONTEXT', expected '$PROFILE'. Switch context deliberately, then rerun."

kubectl wait --for=condition=Ready nodes --all --timeout=90s >/dev/null || die "One or more Minikube nodes are not Ready."
kubectl get namespace "$NAMESPACE" >/dev/null || die "Application namespace '$NAMESPACE' is missing."
kubectl get namespace "$DATA_NAMESPACE" >/dev/null || die "Data namespace '$DATA_NAMESPACE' is missing."
kubectl get resourcequota shopsphere-quota -n "$NAMESPACE" >/dev/null || die "Expected ResourceQuota shopsphere-quota is missing."

APP_NODE_COUNT="$(kubectl get nodes -l node-role.shopsphere.io=application --no-headers | wc -l | tr -d ' ')"
[[ "$APP_NODE_COUNT" -ge 2 ]] || die "Expected at least two application-labeled nodes; found $APP_NODE_COUNT."

for secret in account-service-secret product-service-secret rabbitmq-secret; do
  kubectl get secret "$secret" -n "$NAMESPACE" >/dev/null || die "Required Secret '$secret' is missing in '$NAMESPACE'."
done
kubectl get secret shopsphere-postgres-secret -n "$DATA_NAMESPACE" >/dev/null || die "PostgreSQL Secret is missing in '$DATA_NAMESPACE'."

log "Preflight: preserve and verify persistent data claims"
kubectl get pvc -n "$DATA_NAMESPACE" -o wide
kubectl get pvc -n "$NAMESPACE" -o wide
if kubectl get pvc -n "$DATA_NAMESPACE" -o json | python3 -c '
import json,sys
items=json.load(sys.stdin).get("items",[])
required=[p for p in items if p.get("metadata",{}).get("name","").startswith("postgres")]
if not required:
    raise SystemExit("No PostgreSQL PVC found; refusing to deploy without confirming persistent storage.")
bad=[p["metadata"]["name"] for p in required if p.get("status",{}).get("phase")!="Bound"]
if bad:
    raise SystemExit("PostgreSQL PVC is not Bound: "+", ".join(bad))
'; then :; else die "PostgreSQL persistent storage check failed."; fi

log "Server-side validation of availability policy"
kubectl apply --dry-run=server -f infrastructure/kubernetes/availability/pod-disruption-budgets.yaml >/dev/null   || die "Kubernetes rejected the availability policy manifest."

log "Deploying application stack using the existing safe deployment workflow"
# The underlying workflow preserves namespaces and PVCs. It builds local images,
# validates the frontend twice, bootstraps Search DB only when absent, and waits for rollouts.
bash scripts/deploy-minikube-all.sh

log "Applying PodDisruptionBudgets"
kubectl apply -f infrastructure/kubernetes/availability/pod-disruption-budgets.yaml

log "Verifying every Deployment and RabbitMQ StatefulSet rollout"
while IFS= read -r deployment; do
  [[ -n "$deployment" ]] || continue
  kubectl rollout status "$deployment" -n "$NAMESPACE" --timeout="$TIMEOUT"     || die "Rollout failed for $deployment."
done < <(kubectl get deployments -n "$NAMESPACE" -o name | sort)

kubectl rollout status statefulset/rabbitmq -n "$NAMESPACE" --timeout="$TIMEOUT"   || die "RabbitMQ StatefulSet rollout failed."
kubectl wait --for=condition=Ready pod/rabbitmq-0 -n "$NAMESPACE" --timeout=90s   || die "RabbitMQ pod is not Ready."
kubectl exec -n "$NAMESPACE" rabbitmq-0 -- rabbitmq-diagnostics -q ping   || die "RabbitMQ broker health check failed."

log "Verifying all persistent volume claims remain Bound"
for ns in "$DATA_NAMESPACE" "$NAMESPACE"; do
  kubectl get pvc -n "$ns" -o json | python3 -c '
import json,sys
items=json.load(sys.stdin).get("items",[])
bad=[p["metadata"]["name"] for p in items if p.get("status",{}).get("phase")!="Bound"]
if bad:
    raise SystemExit("Unbound PVCs: "+", ".join(bad))
'
done

log "Final state"
kubectl get deployments,statefulsets,pods,services,pdb -n "$NAMESPACE" -o wide
kubectl get pvc -n "$DATA_NAMESPACE" -o wide
kubectl get networkpolicies -n "$NAMESPACE"

printf '\nShopSphere Minikube production-style deployment completed.\n'
printf 'Preview: kubectl port-forward -n %s service/frontend 8080:80\n' "$NAMESPACE"
printf 'Then open http://localhost:8080\n'
printf '\nImportant: Minikube remains a single-cluster learning/staging environment. PostgreSQL and RabbitMQ are single-instance here. Cart, Order, Billing, and File are startup/API scaffolds, not completed business workflows.\n'
printf 'No namespace, PVC, or database was deleted by this script.\n'
