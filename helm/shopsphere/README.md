# ShopSphere Helm chart

This chart deploys the currently enabled ShopSphere application layer into the existing `shopsphere` namespace.

## Default deployment profile

Enabled by default:

- Frontend (2 replicas) and NGINX Ingress
- Account Service
- Product Service (REST API backed by PostgreSQL)
- Default-deny, DNS, ingress, PostgreSQL, and frontend-to-service NetworkPolicies
- PodDisruptionBudgets for Frontend, Account, and Product

Intentionally disabled by default:

- RabbitMQ StatefulSet and Service
- Search Service and its database initialization container
- Product-to-RabbitMQ event publishing
- `/api/search` Ingress route and RabbitMQ/Search-specific NetworkPolicies and PDBs

This is deliberate for the current Minikube stage: RabbitMQ has been unstable and Search depends on RabbitMQ. The chart must not adopt, restart, scale, or delete the existing RabbitMQ StatefulSet or its PVC. Keeping these features disabled does not delete existing Kubernetes resources or persistent data.

## Existing PostgreSQL dependency and Secrets

PostgreSQL remains independently managed in `shopsphere-data`. This chart does not manage its Deployment, Service, Secret, PVC, PV, or database contents. The PostgreSQL Service must be reachable at `postgres.shopsphere-data.svc.cluster.local:5432`.

Required Secrets in `shopsphere`:

| Secret | Required keys | Used by |
|---|---|---|
| `account-service-secret` | `DB_USERNAME`, `DB_PASSWORD`, `JWT_SECRET` | Account |
| `product-service-secret` | `DB_USERNAME`, `DB_PASSWORD` | Product |

RabbitMQ and Search Secrets are not required for this default profile. Never commit secret values or put them in Helm values. Check only Secret names/key metadata; do not print Secret data.

```bash
kubectl get secrets -n shopsphere
kubectl get secrets -n shopsphere-data
```

## Build and load application images

```bash
cd ~/ShopSphere

docker build -t shopsphere/account-service:helm-v1 \
  -f services/account-service/Dockerfile services/account-service
docker build -t shopsphere/product-service:outbox-v1 \
  -f services/product-service/Dockerfile services/product-service

minikube image load shopsphere/account-service:helm-v1 -p shopsphere
minikube image load shopsphere/product-service:outbox-v1 -p shopsphere
```

The Frontend image remains `shopsphere/frontend:v1`.

## Validate and preflight

```bash
helm lint --strict ./helm/shopsphere
helm template shopsphere ./helm/shopsphere --namespace shopsphere > /tmp/shopsphere-rendered.yaml

minikube status -p shopsphere
kubectl config current-context
kubectl get nodes -o wide
kubectl get resourcequota shopsphere-quota -n shopsphere
kubectl get pvc -n shopsphere
kubectl get pvc -n shopsphere-data
kubectl get deploy,svc,ingress,networkpolicy -n shopsphere
```

Review the rendered YAML before any installation. Confirm that it contains Account, Product, Frontend, PostgreSQL access, and the expected Ingress routes, and contains no RabbitMQ or Search workload, Service, route, Secret reference, or network policy.

A server-side dry run is a validation step, not permission to install:

```bash
helm upgrade --install shopsphere ./helm/shopsphere \
  --namespace shopsphere \
  --take-ownership \
  --dry-run=server
```

Do not run the real install until the rendered resources have been compared with the live cluster and the ownership/adoption plan has been reviewed. In particular, confirm that the existing PostgreSQL policy adoption is correct. The chart does not manage PostgreSQL data.

## Re-enabling asynchronous Search later

Do not enable RabbitMQ or Search just to make the chart render. Re-enable them only after RabbitMQ health, storage, resource sizing, credentials, network paths, Search database readiness, and recovery procedures have been verified. Then update the values, NetworkPolicies, Ingress, CI assertions, and rollout plan together. A single-node RabbitMQ broker is not highly available.

## Safe cleanup

The audit script is read-only:

```bash
bash scripts/audit-minikube-cleanup.sh
```

Do not delete PostgreSQL or RabbitMQ PVCs/PVs, namespaces, Secrets, or database resources as a cleanup shortcut. Do not use `helm uninstall` as a cleanup shortcut.

## Production hardening still required

This Minikube profile is a learning and validation environment, not a highly available production platform. Before internet-facing production, complete:

- Managed/HA PostgreSQL, automated backups, point-in-time recovery, and tested restore
- A properly operated multi-node messaging platform if asynchronous Search is enabled
- TLS Ingress, DNS, cert-manager, WAF/rate limits, and external secret management
- Immutable image digests from a secured registry, image scanning/signing, and promotion controls
- Metrics, logs, traces, alerting, and tested incident/runbook procedures
- Load, failure-injection, restore, and disaster-recovery tests
