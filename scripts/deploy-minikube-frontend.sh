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
IMAGE="shopsphere/frontend:ui-redesign-$(git rev-parse --short HEAD)"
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
docker run -d --rm --name "$TEST_NAME" -p "127.0.0.1:$TEST_PORT:8080" "$IMAGE" >/dev/null
for attempt in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:$TEST_PORT/healthz" >/dev/null; then break; fi
  [[ "$attempt" -lt 30 ]] || { echo "Pre-deploy smoke test 1 failed." >&2; exit 1; }
  sleep 2
done
curl -fsS "http://127.0.0.1:$TEST_PORT/" | grep -q '<div id="root"></div>'
docker rm -f "$TEST_NAME" >/dev/null

echo "==> Pre-deployment container smoke test pass 2/2"
docker run -d --rm --name "$TEST_NAME" -p "127.0.0.1:$TEST_PORT:8080" "$IMAGE" >/dev/null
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
if [[ -z "$PREVIOUS_IMAGE" ]]; then
  echo "Could not identify the current image for container $CONTAINER; deployment stopped." >&2
  exit 1
fi
kubectl set image "deployment/$DEPLOYMENT" "$CONTAINER=$IMAGE" -n "$NAMESPACE"
if ! kubectl rollout status "deployment/$DEPLOYMENT" -n "$NAMESPACE" --timeout=180s; then
  echo "Rollout failed. Restoring previous image: $PREVIOUS_IMAGE" >&2
  kubectl set image "deployment/$DEPLOYMENT" "$CONTAINER=$PREVIOUS_IMAGE" -n "$NAMESPACE" || true
  exit 1
fi

echo "==> Post-deployment smoke test (two requests)"
kubectl port-forward -n "$NAMESPACE" "service/$SERVICE" "$FORWARD_PORT:80" >/tmp/shopsphere-frontend-port-forward.log 2>&1 &
PORT_FORWARD_PID=$!
for attempt in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:$FORWARD_PORT/healthz" >/dev/null 2>&1; then break; fi
  [[ "$attempt" -lt 30 ]] || { cat /tmp/shopsphere-frontend-port-forward.log >&2; echo "Could not reach frontend service after rollout." >&2; exit 1; }
  sleep 2
done
for pass in 1 2; do
  curl -fsS "http://127.0.0.1:$FORWARD_PORT/healthz" >/dev/null
  curl -fsS "http://127.0.0.1:$FORWARD_PORT/" | grep -q '<div id="root"></div>'
  echo "Post-deployment check $pass/2 passed."
done

echo
echo "ShopSphere redesigned frontend is deployed successfully."
echo "Namespace: $NAMESPACE | Deployment: $DEPLOYMENT | Image: $IMAGE"
echo "Local preview: kubectl port-forward -n $NAMESPACE service/$SERVICE 8080:80"
echo "Then open http://localhost:8080"
