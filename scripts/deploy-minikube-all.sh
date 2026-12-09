#!/usr/bin/env bash
# Deploy the ShopSphere stack to an existing Minikube profile.
# Safe to rerun: never deletes namespaces, PVCs, or database data.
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
[[ -f .env ]] || die "Missing .env. Run ./scripts/start.sh once to generate local credentials."
[[ -x scripts/deploy-minikube-frontend.sh ]] || die "Missing frontend deployment script."

log "Preflight: checking Minikube, namespaces, quota, and existing Secrets"
minikube status -p "$PROFILE" >/dev/null || die "Minikube profile '$PROFILE' is not running."
kubectl config use-context "$PROFILE" >/dev/null
kubectl get namespace "$NAMESPACE" >/dev/null
kubectl get namespace "$DATA_NAMESPACE" >/dev/null
kubectl get resourcequota shopsphere-quota -n "$NAMESPACE" >/dev/null || die "ResourceQuota shopsphere-quota is missing."
for secret in account-service-secret product-service-secret rabbitmq-secret; do
  kubectl get secret "$secret" -n "$NAMESPACE" >/dev/null || die "Required Secret '$secret' is missing in '$NAMESPACE'."
done
kubectl get secret shopsphere-postgres-secret -n "$DATA_NAMESPACE" >/dev/null || die "PostgreSQL Secret is missing in '$DATA_NAMESPACE'."

log "Checking service Dockerfiles"
for service in account product search cart order billing file; do
  [[ -f "services/${service}-service/Dockerfile" ]] || die "Missing Dockerfile for ${service}-service."
done

log "Expanding namespace quota for Search and the four scaffold services"
# Current baseline requests are 900m CPU / 1152Mi memory.
# Additional workloads fit within these ceilings; node scheduling remains Kubernetes-controlled.
kubectl patch resourcequota shopsphere-quota -n "$NAMESPACE" --type=merge -p \
  '{"spec":{"hard":{"requests.memory":"2Gi","limits.memory":"4Gi","limits.cpu":"5"}}}' >/dev/null

log "Copying PostgreSQL Secret to the application namespace without printing its values"
kubectl get secret shopsphere-postgres-secret -n "$DATA_NAMESPACE" -o json |
APP_NAMESPACE="$NAMESPACE" python3 -c '
import json, os, sys
obj = json.load(sys.stdin)
meta = obj["metadata"]
meta["namespace"] = os.environ["APP_NAMESPACE"]
for key in ("resourceVersion", "uid", "creationTimestamp", "managedFields", "selfLink"):
    meta.pop(key, None)
print(json.dumps(obj))
' | kubectl apply -f -

log "Ensuring RabbitMQ exists, with a startup-safe health check"
if ! kubectl get statefulset rabbitmq -n "$NAMESPACE" >/dev/null 2>&1; then
  kubectl apply -f infrastructure/kubernetes/applications/rabbitmq.yaml
fi
if ! kubectl get service rabbitmq -n "$NAMESPACE" >/dev/null 2>&1; then
  die "RabbitMQ headless Service is missing. Reapply infrastructure/kubernetes/applications/rabbitmq.yaml."
fi
kubectl patch statefulset rabbitmq -n "$NAMESPACE" --type=strategic -p "
spec:
  template:
    spec:
      containers:
        - name: rabbitmq
          startupProbe:
            exec:
              command: [\"rabbitmq-diagnostics\", \"-q\", \"ping\"]
            periodSeconds: 10
            timeoutSeconds: 5
            failureThreshold: 30
          readinessProbe:
            timeoutSeconds: 5
          livenessProbe:
            timeoutSeconds: 5
" >/dev/null
kubectl rollout status statefulset/rabbitmq -n "$NAMESPACE" --timeout="$TIMEOUT" || die "RabbitMQ rollout failed; inspect rabbitmq-0 events and logs."
kubectl wait --for=condition=Ready pod/rabbitmq-0 -n "$NAMESPACE" --timeout=60s || die "RabbitMQ is not Ready."
kubectl exec -n "$NAMESPACE" rabbitmq-0 -- rabbitmq-diagnostics -q ping || die "RabbitMQ ping failed."

log "Applying Product/Search broker and database network policies"
kubectl apply -f infrastructure/kubernetes/networking/product-to-postgres.yaml
kubectl apply -f infrastructure/kubernetes/networking/product-to-rabbitmq.yaml

log "Allowing the one-time Search DB bootstrap Job to reach PostgreSQL"
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: search-db-bootstrap-to-postgres
  namespace: ${NAMESPACE}
spec:
  podSelector:
    matchLabels:
      job-name: shopsphere-search-database-bootstrap
  policyTypes: [Egress]
  egress:
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: ${DATA_NAMESPACE}
          podSelector:
            matchLabels:
              app: postgres
      ports:
        - protocol: TCP
          port: 5432
EOF

log "Creating the Search database if it does not already exist"
if kubectl get job shopsphere-search-database-bootstrap -n "$NAMESPACE" >/dev/null 2>&1; then
  SUCCEEDED="$(kubectl get job shopsphere-search-database-bootstrap -n "$NAMESPACE" -o jsonpath='{.status.succeeded}')"
  if [[ "$SUCCEEDED" != "1" ]]; then
    kubectl delete job shopsphere-search-database-bootstrap -n "$NAMESPACE" --wait=true
  fi
fi
kubectl apply -f infrastructure/kubernetes/applications/search-database-bootstrap.yaml
kubectl wait --for=condition=complete job/shopsphere-search-database-bootstrap -n "$NAMESPACE" --timeout=180s \
  || die "Search DB bootstrap failed. Inspect Job logs and NetworkPolicy."

log "Building and loading all seven backend images"
for service in account product search cart order billing file; do
  image="shopsphere/${service}-service:local"
  log "Building $image"
  docker build -t "$image" -f "services/${service}-service/Dockerfile" "services/${service}-service"
  minikube image load -p "$PROFILE" "$image"
done

log "Rolling Account and Product onto the locally built images"
kubectl set image deployment/account-service account-service=shopsphere/account-service:local -n "$NAMESPACE"
kubectl set image deployment/product-service product-service=shopsphere/product-service:local -n "$NAMESPACE"
kubectl rollout status deployment/account-service -n "$NAMESPACE" --timeout="$TIMEOUT" || die "Account Service rollout failed."
kubectl rollout status deployment/product-service -n "$NAMESPACE" --timeout="$TIMEOUT" || die "Product Service rollout failed."

log "Deploying Search Service"
kubectl apply -f infrastructure/kubernetes/applications/search-service.yaml
kubectl set image deployment/search-service search-service=shopsphere/search-service:local -n "$NAMESPACE"
kubectl rollout status deployment/search-service -n "$NAMESPACE" --timeout="$TIMEOUT" || die "Search Service rollout failed."

log "Deploying Cart, Order, Billing, and File scaffold services"
# These are process-level API scaffolds, not complete persisted cart/order/payment workflows.
for service in cart order billing file; do
  manifest="/tmp/shopsphere-${service}-service.yaml"
  cat > "$manifest" <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ${service}-service
  namespace: ${NAMESPACE}
  labels:
    app: ${service}-service
spec:
  replicas: 1
  selector:
    matchLabels:
      app: ${service}-service
  template:
    metadata:
      labels:
        app: ${service}-service
    spec:
      nodeSelector:
        node-role.shopsphere.io: application
      containers:
        - name: ${service}-service
          image: shopsphere/${service}-service:local
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 8080
          resources:
            requests:
              cpu: 25m
              memory: 64Mi
            limits:
              cpu: 200m
              memory: 192Mi
          startupProbe:
            tcpSocket:
              port: http
            periodSeconds: 5
            timeoutSeconds: 2
            failureThreshold: 60
          readinessProbe:
            tcpSocket:
              port: http
            periodSeconds: 5
            timeoutSeconds: 2
          livenessProbe:
            tcpSocket:
              port: http
            periodSeconds: 10
            timeoutSeconds: 2
---
apiVersion: v1
kind: Service
metadata:
  name: ${service}-service
  namespace: ${NAMESPACE}
spec:
  type: ClusterIP
  selector:
    app: ${service}-service
  ports:
    - name: http
      port: 8080
      targetPort: http
EOF
  kubectl apply -f "$manifest"
  kubectl rollout status "deployment/${service}-service" -n "$NAMESPACE" --timeout="$TIMEOUT" || die "${service^} Service rollout failed."
done

log "Allowing frontend access to Account, Product, and Search APIs"
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: frontend-to-app-apis
  namespace: ${NAMESPACE}
spec:
  podSelector:
    matchLabels:
      app: frontend
  policyTypes: [Egress]
  egress:
    - to:
        - podSelector:
            matchLabels:
              app: account-service
        - podSelector:
            matchLabels:
              app: product-service
        - podSelector:
            matchLabels:
              app: search-service
      ports:
        - protocol: TCP
          port: 8080
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: app-apis-from-frontend
  namespace: ${NAMESPACE}
spec:
  podSelector:
    matchExpressions:
      - key: app
        operator: In
        values: [account-service, product-service, search-service]
  policyTypes: [Ingress]
  ingress:
    - from:
        - podSelector:
            matchLabels:
              app: frontend
      ports:
        - protocol: TCP
          port: 8080
EOF

log "Running frontend validation twice, container smoke tests twice, and safe rollout"
bash scripts/deploy-minikube-frontend.sh

log "Final deployment status"
kubectl get deployments,statefulsets,pods,services -n "$NAMESPACE" -o wide
printf '\nShopSphere deployment completed.\n'
printf 'Preview: kubectl port-forward -n %s service/frontend 8080:80\n' "$NAMESPACE"
printf 'Then open http://localhost:8080\n'
printf 'Existing PostgreSQL and RabbitMQ PVC data was preserved.\n'
