# ShopSphere Helm chart

This chart manages the application workloads in the `shopsphere` namespace:

- Account Service
- Product Service
- Frontend and NGINX Ingress
- Application-namespace NetworkPolicies
- Frontend, Account, and Product PodDisruptionBudgets

RabbitMQ and Search are intentionally excluded while messaging is paused. Product continues to use PostgreSQL; its RabbitMQ credentials and broker connection are not injected by this chart. Cart, Order, Billing, and File scaffolds are optional and disabled by default.

## Resources deliberately outside this release

The chart does **not** create, replace, or delete:

- The PostgreSQL Deployment, Service, Secret, or PVC in `shopsphere-data`
- Any PostgreSQL database or table
- RabbitMQ StatefulSet, Service, Secret, PVC, or data
- Namespaces, ResourceQuotas, StorageClasses, or PersistentVolumes

The existing PostgreSQL Service is expected at `postgres.shopsphere-data.svc.cluster.local:5432`. Existing application Secrets must already exist in the `shopsphere` namespace:

- `account-service-secret`: `DB_USERNAME`, `DB_PASSWORD`, `JWT_SECRET`
- `product-service-secret`: `DB_USERNAME`, `DB_PASSWORD`

Secret values must never be committed to this repository or placed in values files.

## Validate locally

From the repository root:

```bash
helm lint ./helm/shopsphere
helm template shopsphere ./helm/shopsphere --namespace shopsphere
helm template shopsphere ./helm/shopsphere --namespace shopsphere --debug > /tmp/shopsphere-rendered.yaml
```

Review the rendered YAML before changing the cluster. Confirm that the Ingress has no `/api/search` route and Product has no RabbitMQ Secret references.

## Adopt the existing kubectl-managed resources

The current cluster resources were originally created with kubectl. Helm must take ownership of matching resources during migration. With Helm 4.3.x:

```bash
helm upgrade --install shopsphere ./helm/shopsphere \
  --namespace shopsphere \
  --take-ownership \
  --dry-run=server
```

Review the server-side dry run and confirm the existing resources and Secret names. Only then perform the real release:

```bash
helm upgrade --install shopsphere ./helm/shopsphere \
  --namespace shopsphere \
  --take-ownership \
  --wait \
  --timeout 8m
```

This is an adoption/update, not a clean-slate install. Do not delete the namespace or existing database resources to make Helm install succeed.

## Rollback and inspection

```bash
helm list -n shopsphere
helm status shopsphere -n shopsphere
helm history shopsphere -n shopsphere
helm get manifest shopsphere -n shopsphere
helm rollback shopsphere <REVISION> -n shopsphere --wait
```

Do not use `helm uninstall` as a cleanup shortcut. It removes resources owned by the release.

## Cleanup audit

Run the read-only audit:

```bash
bash scripts/audit-minikube-cleanup.sh
```

After reviewing its output and after the Helm release is healthy, the explicit pause/cleanup action is:

```bash
bash scripts/audit-minikube-cleanup.sh --apply
```

The apply mode asks for confirmation, scales Search and RabbitMQ to zero if present, and removes only the obsolete RabbitMQ/Search NetworkPolicies listed in the script. It does not delete PVCs, PVs, databases, Secrets, namespaces, or Services. RabbitMQ's existing PVC is retained.

## Important networking notes

- Default-deny and DNS egress policies are included for the application namespace.
- Account and Product egress to PostgreSQL is limited to TCP/5432 and the PostgreSQL pod selector in `shopsphere-data`.
- NGINX Ingress Controller access is allowed only to the frontend, Account, and Product HTTP ports.
- The frontend-to-Product policy is retained from the current manifest set.
- The existing `shopsphere-data-allow-app` policy is outside this release. Review it separately before tightening PostgreSQL ingress; NetworkPolicy allow rules are additive.
- NetworkPolicy enforcement depends on the Minikube CNI implementation.

## Optional scaffolds

The Cart, Order, Billing, and File process-level scaffolds are disabled by default. Enable them only after their images have been built and validated:

```bash
helm upgrade --install shopsphere ./helm/shopsphere \
  --namespace shopsphere \
  --take-ownership \
  --set scaffolds.enabled=true
```

These are process-level API scaffolds, not complete persisted commerce workflows.
