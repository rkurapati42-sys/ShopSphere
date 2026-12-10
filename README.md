# ShopSphere

A production-style microservices  project using Spring Boot / Java 21, PostgreSQL, RabbitMQ, React and an unprivileged Nginx frontend.

## My Full-stack understanding and implementation 

Requirements: Docker Engine, Docker Compose v2, and `curl` + `openssl` in WSL/Linux.

From the repository root:

```bash
./scripts/start.sh
```

The script generates a local `.env` with random database, RabbitMQ and JWT credentials if missing; validates Compose; builds and starts PostgreSQL, RabbitMQ, all seven backend services and the frontend; waits for Account, Product and Search health endpoints; and seeds a starter catalogue only if the Product database is empty.

Open **http://localhost:8080**.

RabbitMQ management: **http://localhost:15672**. Its generated login is stored in the local `.env`. PostgreSQL and AMQP are private to the Compose network and are not published to the host.

## Daily commands

| Task | Command |
|---|---|
| Start / rebuild everything | `./scripts/start.sh` |
| Check containers | `./scripts/status.sh` |
| Follow all logs | `./scripts/logs.sh` |
| Follow one service | `./scripts/logs.sh account-service` |
| Stop stack (preserve data) | `./scripts/stop.sh` |

To deliberately delete local database and RabbitMQ data, run `docker compose down --volumes` from the repository root.

## Local request flow

```text
Browser -> Nginx frontend (:8080)
             |-- /api/auth/**, /api/users/** -> Account service
             |-- /api/products/**            -> Product service
             |-- /api/search/**              -> Search service

Account / Product / Search -> PostgreSQL (separate databases)
Product -> RabbitMQ -> Search index consumer
Cart / Order / Billing / File containers are also started by Compose.
```

## Current feature boundaries

- Account registration, login, JWT-backed profile retrieval and logout are connected to Account API.
- Product listing and search are routed through Nginx to Product and Search APIs.
- The cart is a browser-session demo. Checkout/payment, order placement, file workflows, wishlist persistence and newsletter signup are not complete business features yet.
- Cart, Order, Billing and File are currently service scaffolds; their full business workflows and persistent integrations remain to be implemented.
- Compose is a local development/demo environment, not a production deployment. Production still needs managed secrets, TLS/Ingress, image scanning, observability, tested backups, resource sizing and CI/CD promotion controls.

## Kubernetes

Kubernetes manifests remain under `infrastructure/kubernetes`. This Compose workflow is separate from the Minikube/Kubernetes deployment.
