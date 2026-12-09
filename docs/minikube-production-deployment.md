# ShopSphere: production-style Minikube deployment

## Run

After pulling the branch, from the repository root:

```bash
chmod +x scripts/deploy-minikube-production.sh
./scripts/deploy-minikube-production.sh
```

The script expects the existing `shopsphere` Minikube profile, the `shopsphere` and
`shopsphere-data` namespaces, existing application Secrets, and the local `.env`
file. It does not print credential values.

## Deployment safeguards

- Checks the active kubectl context instead of silently switching clusters.
- Requires all Minikube nodes Ready and at least two application-labeled nodes.
- Confirms PostgreSQL persistent storage is Bound before deployment.
- Runs shell syntax and server-side Kubernetes manifest validation.
- Reuses the repository's existing build, frontend double-validation, DB bootstrap,
  image-load, rollout, and smoke-test workflow.
- Applies PodDisruptionBudgets and checks Deployments, RabbitMQ, PVCs, and policies.
- Does not delete namespaces, PVCs, or database data.

## Important scope boundary

This is a production-style **learning/staging deployment profile** on Minikube, not
a production HA platform. A single Minikube cluster does not provide independent
control planes, durable multi-zone storage, managed secrets, external load balancing,
or disaster recovery. PostgreSQL and RabbitMQ remain single-instance in this setup.

Account and Product have implemented application APIs. Search is deployed as the
current integration service. Cart, Order, Billing, and File are still startup/API
scaffolds; the deployment script does not pretend their business workflows,
persistence, payment processing, or file storage are complete.

The PodDisruptionBudgets protect against voluntary eviction when a healthy pod is
available. With one replica they intentionally prevent eviction that would take a
service to zero; they do not provide high availability or make a single replica
fault tolerant.
