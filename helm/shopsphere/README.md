# ShopSphere Helm chart

This chart deploys the ShopSphere application layer into the existing `shopsphere` namespace:

- Frontend (2 replicas) and NGINX Ingress routes
- Account Service
- Product Service with a transactional outbox publisher
- RabbitMQ StatefulSet, headless Service, and persistent volume claim template
- Search Service (HTTP API and RabbitMQ consumer)
- Search init container that creates the Search database idempotently before the API starts
- Default-deny, DNS, ingress, PostgreSQL, RabbitMQ, and service-to-service NetworkPolicies
- PodDisruptionBudgets for Frontend, Account, Product, Search, and RabbitMQ

## Event-driven product search

1. Product create/update/delete and its outbox row commit in the same PostgreSQL transaction.
2. The Product outbox publisher sends persistent messages to the durable `shopsphere.events` topic exchange.
3. Publisher confirms and mandatory returns are checked. Failed or unroutable messages remain in the outbox and retry with backoff.
4. Search declares the durable `search.product.events` queue, binding, dead-letter exchange, and dead-letter queue.
5. Search consumes events and updates `shopsphere_search.search_products`.

This is an at-least-once delivery design: a process can crash after RabbitMQ confirms a message but before the outbox row is marked published, so consumers must remain idempotent. Published outbox rows are retained for seven days. The current Search consumer updates by product ID and source timestamp.

## Required existing dependencies and Secrets

PostgreSQL remains an independently managed dependency in `shopsphere-data`; this chart does not take ownership of its Deployment, Service, Secret, PVC, PV, or database files. The PostgreSQL Service must be available at `postgres.shopsphere-data.svc.cluster.local:5432`. The chart does adopt the existing `shopsphere-data-allow-app` NetworkPolicy and narrows PostgreSQL ingress to Account, Product, and Search pods only.

These Secrets must exist in the `shopsphere` namespace before installation:

| Secret | Required keys | Used by |
|---|---|---|
| `account-service-secret` | `DB_USERNAME`, `DB_PASSWORD`, `JWT_SECRET` | Account |
| `product-service-secret` | `DB_USERNAME`, `DB_PASSWORD` | Product |
| `rabbitmq-secret` | `RABBITMQ_DEFAULT_USER`, `RABBITMQ_DEFAULT_PASS` | RabbitMQ, Product, Search |
| `shopsphere-postgres-secret` | `POSTGRES_USER`, `POSTGRES_PASSWORD` | Search database initialization and Search |

The `shopsphere-postgres-secret` used by the application namespace is a Secret copy of the credentials held in `shopsphere-data`. Keep the copies synchronized during credential rotation. Never commit secret values or place them in Helm values.

Check only Secret names and key metadata before deployment; do not print Secret data:

```bash
kubectl get secrets -n shopsphere
kubectl get secrets -n shopsphere-data
```

## Persistent data and safe RabbitMQ adoption

The existing RabbitMQ StatefulSet uses the claim template `rabbitmq-data`, storage class `standard`, and a 2Gi volume. This chart preserves those immutable claim-template settings and explicitly sets PVC retention to `Retain`. Adopting the StatefulSet updates its probes/resources and restarts the broker, but it must reuse the existing `rabbitmq-data-rabbitmq-0` PVC.

Do not delete the RabbitMQ StatefulSet's PVC, PostgreSQL PVC/PV, namespaces, or database resources to make Helm installation succeed. Do not run `helm uninstall` as a cleanup shortcut.

RabbitMQ currently runs as a **single-node broker** in this Minikube profile. Persistent storage and publisher confirms improve durability, but one broker node is not highly available. A true production RabbitMQ deployment should use the RabbitMQ Cluster Operator with a three-member cluster and quorum queues, plus tested backups and recovery.

## Resource sizing for this Minikube profile

Default requests and limits are intentionally sized to fit the existing `shopsphere-quota` (1.5 CPU / 1500Mi requests and 3 CPU / 3Gi limits), including the Search database init container. This is a constrained lab profile, not a production capacity recommendation. Scale only after measuring pod usage and updating ResourceQuota and node capacity together. The single-replica PDBs intentionally block voluntary eviction of those pods; add healthy replicas before draining their nodes.

## Validate locally

From the repository root:

```bash
helm lint --strict ./helm/shopsphere
helm template shopsphere ./helm/shopsphere --namespace shopsphere > /tmp/shopsphere-rendered.yaml
```

Review that the rendered manifest includes RabbitMQ, Search, `/api/search`, the outbox-enabled Product configuration, the Search DB init container, and all broker/database NetworkPolicies.

## Build and load the application images

The chart deliberately uses new, unique tags for the code/configuration in this branch. Build and load these images into the `shopsphere` Minikube profile before installing; do not reuse an old `v2` image for the Product or Search code:

```bash
cd ~/ShopSphere

docker build -t shopsphere/account-service:helm-v1 \
  -f services/account-service/Dockerfile services/account-service
docker build -t shopsphere/product-service:outbox-v1 \
  -f services/product-service/Dockerfile services/product-service
docker build -t shopsphere/search-service:messaging-v1 \
  -f services/search-service/Dockerfile services/search-service

minikube image load shopsphere/account-service:helm-v1 -p shopsphere
minikube image load shopsphere/product-service:outbox-v1 -p shopsphere
minikube image load shopsphere/search-service:messaging-v1 -p shopsphere
```

The Frontend image remains `shopsphere/frontend:v1`. RabbitMQ and the Search init-container PostgreSQL client are pulled from their configured upstream images when they are not already cached.

## Preflight and adopt existing resources

First confirm the cluster and required resources:

```bash
minikube status -p shopsphere
kubectl config use-context shopsphere
kubectl get nodes -o wide
kubectl get resourcequota shopsphere-quota -n shopsphere
kubectl get pvc -n shopsphere
kubectl get pvc -n shopsphere-data
kubectl get statefulset rabbitmq -n shopsphere
kubectl get secret account-service-secret product-service-secret rabbitmq-secret shopsphere-postgres-secret -n shopsphere
```

Render and review the server-side dry run. Helm 4.3.x supports `--take-ownership` for adopting the existing kubectl-managed application resources:

```bash
helm upgrade --install shopsphere ./helm/shopsphere \
  --namespace shopsphere \
  --take-ownership \
  --dry-run=server
```

The Search Deployment's init container waits for PostgreSQL and creates `shopsphere_search` only if it does not already exist. It uses the Search pod's normal, narrowly scoped PostgreSQL network permission. The supplied database user must have permission to create a database on first install; if `shopsphere_search` already exists, no database is created. Confirm that the database Secret is present and PostgreSQL is reachable.

After reviewing the dry run and confirming the existing RabbitMQ PVC will be retained, apply the release:

```bash
helm upgrade --install shopsphere ./helm/shopsphere \
  --namespace shopsphere \
  --take-ownership \
  --wait \
  --timeout 12m
```

This adoption/update restarts RabbitMQ to apply the longer startup timeout and higher resource allocation. It must not recreate its PVC.

## Post-deployment verification

```bash
helm status shopsphere -n shopsphere
kubectl get deploy,statefulset,pods,svc,ingress -n shopsphere -o wide
kubectl get pvc -n shopsphere
kubectl get networkpolicy -n shopsphere
kubectl rollout status statefulset/rabbitmq -n shopsphere --timeout=12m
kubectl rollout status deployment/product-service -n shopsphere --timeout=8m
kubectl rollout status deployment/search-service -n shopsphere --timeout=8m
kubectl logs deployment/product-service -n shopsphere --since=10m
kubectl logs deployment/search-service -n shopsphere --since=10m
```

Create or update a product through the Product API, then query `/api/search/products` and verify that the event appears. Also inspect the RabbitMQ management interface only through a secured port-forward; do not expose port 15672 through the public Ingress.

## Rollback and inspection

```bash
helm list -n shopsphere
helm history shopsphere -n shopsphere
helm get manifest shopsphere -n shopsphere
helm rollback shopsphere <REVISION> -n shopsphere --wait
```

Rollback application changes deliberately. Do not roll back or delete persistent data blindly.

## Cleanup audit

The audit script is read-only. It lists workloads, services/endpoints, policies, PVCs/PVs, and Secret names. It does not scale down RabbitMQ or Search and does not delete network policies or persistent data:

```bash
bash scripts/audit-minikube-cleanup.sh
```

## Production hardening still required beyond this Minikube deployment

For an internet-facing production environment, complete these before calling it highly available:

- Three-node RabbitMQ cluster with quorum queues, TLS, user/vhost isolation, and tested backup/restore
- Managed or HA PostgreSQL with automated backups, point-in-time recovery, and schema migrations (Flyway/Liquibase)
- Multiple Account/Product/ Search replicas with HPA, topology spread, and replica-aware PDBs
- TLS Ingress, DNS, cert-manager, WAF/rate limits, and external secret management
- Immutable image digests from a secured registry, image scanning/signing, and a promotion pipeline
- Metrics, logs, traces, alerting, queue-depth/DLQ monitoring, and an outbox backlog alert
- Load, failure-injection, restore, and disaster-recovery tests

This chart establishes production-oriented deployment and messaging patterns for the local lab; the single-node Minikube/RabbitMQ/PostgreSQL topology is not itself a highly available production platform.
