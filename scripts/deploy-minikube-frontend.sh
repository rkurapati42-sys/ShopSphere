#!/usr/bin/env bash
# Build, test twice, then roll out the redesigned ShopSphere frontend to Minikube.
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PROFILE="${MINIKUBE_PROFILE:-shopsphere}"
NAMESPACE="${K8S_NAMESPACE:-shopsphere}"
DEPLOYMENT="${FRONTEND_DEPLOYMENT:-frontend}"
CONTAINER="${FRONTEND_CONTAINER:-frontend}"
SERVICE="${FRONTEND_SERVICE:-frontend}"
TEST_PORT="${FRONTEND_TEST_PORT:-18081}"
FORWARD_PORT="${FRONTEND_FORWARD_PORT:-18080}"
BUILD_FINGERPRINT="$(find frontend -type f \
  ! -path '*/node_modules/*' ! -path '*/dist/*' -print0 | sort -z | \
  xargs -0 sha256sum | sha256sum | cut -c1-10)"
IMAGE="shopsphere/frontend:ui-redesign-$(git rev-parse --short HEAD)-$BUILD_FINGERPRINT"
TEST_NAME="shopsphere-frontend-preflight"

for cmd in docker minikube kubectl npm curl; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Missing required command: $cmd" >&2; exit 1; }
done

echo "==> Checking Minikube profile: $PROFILE"
minikube status -p "$PROFILE" >/dev/null
kubectl config use-context "$PROFILE" >/dev/null
kubectl get namespace "$NAMESPACE" >/dev/null
kubectl get deployment "$DEPLOYMENT" -n "$NAMESPACE" >/dev/null
kubectl get service "$SERVICE" -n "$NAMESPACE" >/dev/null

echo "==> Installing locked frontend dependencies"
npm --prefix frontend ci

echo "==> Frontend validation pass 1/2"
npm --prefix frontend run lint
npm --prefix frontend run build
FIRST_BUILD="$(find frontend/dist -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')"

echo "==> Frontend validation pass 2/2"
npm --prefix frontend run lint
npm --prefix frontend run build
SECOND_BUILD="$(find frontend/dist -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')"
if [[ "$FIRST_BUILD" != "$SECOND_BUILD" ]]; then
  echo "Build output differs between validation passes; deployment stopped." >&2
  exit 1
fi
echo "Both lint/build passes succeeded and produced identical assets."

echo "==> Building immutable frontend image: $IMAGE"
docker build --pull -t "$IMAGE" -f frontend/Dockerfile frontend

cleanup() {
  docker rm -f "$TEST_NAME" >/dev/null 2>&1 || true
  if [[ -n "${PORT_FORWARD_PID:-}" ]]; then
    kill "$PORT_FORWARD_PID" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

echo "==> Pre-deployment container smoke test pass 1/2"
docker rm -f "$TEST_NAME" >/dev/null 2>&1 || true
docker run -d --rm --name "$TEST_NAME" \
  -e NGINX_RESOLVER=127.0.0.11 \
  -e NGINX_ENVSUBST_FILTER='^NGINX_' \
  -p "127.0.0.1:$TEST_PORT:8080" "$IMAGE" >/dev/null
for attempt in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:$TEST_PORT/healthz" >/dev/null; then break; fi
  [[ "$attempt" -lt 30 ]] || { echo "Pre-deploy smoke test 1 failed." >&2; exit 1; }
  sleep 2
done
curl -fsS "http://127.0.0.1:$TEST_PORT/" | grep -q '<div id="root"></div>'
docker rm -f "$TEST_NAME" >/dev/null

echo "==> Pre-deployment container smoke test pass 2/2"
docker run -d --rm --name "$TEST_NAME" \
  -e NGINX_RESOLVER=127.0.0.11 \
  -e NGINX_ENVSUBST_FILTER='^NGINX_' \
  -p "127.0.0.1:$TEST_PORT:8080" "$IMAGE" >/dev/null
for attempt in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:$TEST_PORT/healthz" >/dev/null; then break; fi
  [[ "$attempt" -lt 30 ]] || { echo "Pre-deploy smoke test 2 failed." >&2; exit 1; }
  sleep 2
done
curl -fsS "http://127.0.0.1:$TEST_PORT/" | grep -q '<div id="root"></div>'
docker rm -f "$TEST_NAME" >/dev/null
echo "Both pre-deployment smoke tests passed."

echo "==> Loading tested image into Minikube"
minikube image load -p "$PROFILE" "$IMAGE"

echo "==> Applying frontend image to existing Kubernetes Deployment"
PREVIOUS_IMAGE="$(kubectl get deployment "$DEPLOYMENT" -n "$NAMESPACE" -o jsonpath="{.spec.template.spec.containers[?(@.name==\"$CONTAINER\")].image}")"
PREVIOUS_REVISION="$(kubectl get deployment "$DEPLOYMENT" -n "$NAMESPACE" -o jsonpath='{.metadata.annotations.deployment\.kubernetes\.io/revision}')"
if [[ -z "$PREVIOUS_IMAGE" || -z "$PREVIOUS_REVISION" ]]; then
  echo "Could not identify the previous Deployment image/revision; deployment stopped." >&2
  exit 1
fi

rollback_deployment() {
  echo "Restoring complete previous Deployment revision: $PREVIOUS_REVISION" >&2
  kubectl rollout undo "deployment/$DEPLOYMENT" -n "$NAMESPACE" --to-revision="$PREVIOUS_REVISION" || true
  kubectl rollout status "deployment/$DEPLOYMENT" -n "$NAMESPACE" --timeout=180s || true
}

kubectl apply -f infrastructure/kubernetes/networking/frontend-to-product.yaml

kubectl patch "deployment/$DEPLOYMENT" -n "$NAMESPACE" --type=strategic -p "$(cat <<PATCH
{"spec":{"template":{"spec":{"securityContext":{"fsGroup":101},"containers":[{"name":"$CONTAINER","image":"$IMAGE","env":[{"name":"NGINX_RESOLVER","value":"10.96.0.10"},{"name":"NGINX_ENVSUBST_FILTER","value":"^NGINX_"},{"name":"NGINX_SERVICE_SUFFIX","value":".shopsphere.svc.cluster.local"}],"volumeMounts":[{"name":"nginx-conf","mountPath":"/etc/nginx/conf.d"}]}],"volumes":[{"name":"nginx-conf","emptyDir":{"sizeLimit":"1Mi"}}]}}}}
PATCH
)"

if ! kubectl rollout status "deployment/$DEPLOYMENT" -n "$NAMESPACE" --timeout=180s; then
  echo "Rollout failed." >&2
  rollback_deployment
  exit 1
fi

echo "==> Post-deployment smoke test (two requests)"
kubectl port-forward -n "$NAMESPACE" "service/$SERVICE" "$FORWARD_PORT:80" >/tmp/shopsphere-frontend-port-forward.log 2>&1 &
PORT_FORWARD_PID=$!
for attempt in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:$FORWARD_PORT/healthz" >/dev/null 2>&1; then break; fi
  if [[ "$attempt" -eq 30 ]]; then
    cat /tmp/shopsphere-frontend-port-forward.log >&2
    echo "Could not reach frontend service after rollout." >&2
    rollback_deployment
    exit 1
  fi
  sleep 2
done
for pass in 1 2; do
  if ! {
    curl -fsS --max-time 20 "http://127.0.0.1:$FORWARD_PORT/healthz" >/dev/null &&
    curl -fsS --max-time 20 "http://127.0.0.1:$FORWARD_PORT/" | grep -q '<div id="root"></div>' &&
    curl -fsS --max-time 20 "http://127.0.0.1:$FORWARD_PORT/api/products" >/dev/null
  }; then
    echo "Post-deployment smoke test $pass failed." >&2
    rollback_deployment
    exit 1
  fi
  echo "Post-deployment frontend + Product API check $pass/2 passed."
done

echo
echo "ShopSphere redesigned frontend is deployed successfully."
echo "Namespace: $NAMESPACE | Deployment: $DEPLOYMENT | Image: $IMAGE"
echo "Local preview: kubectl port-forward -n $NAMESPACE service/$SERVICE 8080:80"
echo "Then open http://localhost:8080"
