# Product events through RabbitMQ

## Flow

Product Service commits a product change, then publishes a persistent JSON event after the database transaction commits. RabbitMQ routes `product.created`, `product.updated`, and `product.deleted` to the durable `search.product.events` queue. Search Service consumes the event and upserts its own `search_products` table. Failed messages are dead-lettered to `search.product.events.dlq`.

## Required Kubernetes secrets

Create secrets locally; never commit their values:

```bash
kubectl -n shopsphere create secret generic rabbitmq-secret \
  --from-literal=RABBITMQ_DEFAULT_USER='shopsphere' \
  --from-literal=RABBITMQ_DEFAULT_PASS="$(openssl rand -base64 32)"
```

The Search Service reuses the existing `shopsphere-postgres-secret` in `shopsphere-data`. Create a copy in the application namespace only if your cluster's secret policy requires namespace-local references; Kubernetes Secrets are namespace-scoped, so the Search Deployment currently references a Secret that must exist in `shopsphere`. Copy it without printing its values:

```bash
kubectl -n shopsphere-data get secret shopsphere-postgres-secret -o json \
  | jq 'del(.metadata.uid,.metadata.resourceVersion,.metadata.creationTimestamp,.metadata.managedFields,.metadata.namespace)' \
  | jq '.metadata.namespace="shopsphere"' \
  | kubectl apply -f -
```

## Deployment order

1. Ensure the existing PostgreSQL Secret exists in `shopsphere-data` and create the namespace-local copy described above.
2. Create `rabbitmq-secret` in `shopsphere`.
3. Apply RabbitMQ and wait for its StatefulSet to become Ready.
4. Apply the search database bootstrap Job and wait for completion.
5. Build Product and Search images with tag `v2`, load them into Minikube, then apply the Product and Search deployments and network policies.
6. Verify the queue, consumer logs, and search endpoint.

## Verification

```bash
kubectl -n shopsphere get pods,svc,pvc
kubectl -n shopsphere logs deploy/product-service --tail=100
kubectl -n shopsphere logs deploy/search-service --tail=100
kubectl -n shopsphere port-forward svc/search-service 18082:8080
curl 'http://localhost:18082/api/search/products?q=headphones'
```

Create or update a product through Product Service, then poll Search Service until the event is consumed. RabbitMQ delivery is asynchronous, so a short indexing delay is expected.

## Reliability note

The durable exchange, queue, persistent messages, and dead-letter queue improve resilience. This first implementation publishes after the database commit and logs publish failures; it does **not** provide guaranteed database-to-broker delivery. Before production, implement a transactional outbox with a relay, configure bounded retry/backoff and publisher-confirm handling, and add an operational DLQ redrive procedure.
