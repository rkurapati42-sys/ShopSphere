# Production Frontend Deployment

## Runtime architecture

The frontend is built as a static React application and served by an unprivileged NGINX container:

The Docker build runs `nginx -t` after copying the site configuration, so an invalid NGINX configuration fails the image build.

1. The Docker build stage uses Node.js to run `npm ci` and `npm run build`.
2. Only the generated `dist/` directory is copied into the NGINX runtime image.
3. The NGINX process listens on an unprivileged port (8080) and serves the static files.
4. Kubernetes exposes the frontend through a ClusterIP Service.
5. The NGINX Ingress Controller routes browser traffic to the frontend and API paths to backend Services.

The production container does not run the Vite development server or a Node.js process.

## API routing

The Ingress routes these API prefixes:

| Path | Kubernetes Service |
| --- | --- |
| `/api/auth` | `account-service:8080` |
| `/api/users` | `account-service:8080` |
| `/api/products` | `product-service:8080` |
| `/api/search` | `search-service:8080` |
| `/` | `frontend:80` |

Unknown `/api/` paths return JSON 404 from NGINX instead of the React HTML document.

## Build the image

From the repository root:

```bash
docker build -t shopsphere/frontend:v1 -f frontend/Dockerfile frontend
```

For the local Minikube Docker driver, ensure the image is built into the Docker daemon used by Minikube, or explicitly load it into the Minikube profile before applying the Deployment.

## Kubernetes prerequisites

- The `shopsphere` namespace must exist.
- The NGINX Ingress Controller must be installed in namespace `ingress-nginx`, with an IngressClass named `nginx`.
- The account, product and search Services must exist.
- The ingress-controller NetworkPolicies assume controller pods carry labels `app.kubernetes.io/component=controller` and `app.kubernetes.io/name=ingress-nginx`. Verify actual labels before applying them.
- For local hostname testing, map `shopsphere.local` to the Minikube IP in the client machine's hosts file.
- This manifest uses HTTP for the local Minikube exercise. In a real environment, configure TLS with a managed certificate or cert-manager and a Kubernetes TLS Secret before exposing the application publicly.

## Health and security

- `/healthz` is a lightweight NGINX health endpoint used by Docker and Kubernetes probes.
- The runtime uses a non-root UID, a read-only root filesystem, dropped Linux capabilities and a writable ephemeral `/tmp`.
- Only fingerprinted Vite assets receive long-lived immutable caching; the HTML entry point and non-fingerprinted public files are revalidated.
- NGINX sends a Content Security Policy and baseline browser security headers. The policy permits the current Unsplash image host and Google Fonts domains used by the demo storefront.
- The Deployment uses two replicas and a rolling update strategy. The preferred pod anti-affinity spreads replicas across nodes when possible.

## Known scope

The Ingress currently exposes only API paths implemented by the Account, Product and Search services. Cart, Order, Billing and File API routes should be added when those services expose working endpoints and Services.

## Frontend feature boundaries

- The catalogue is loaded from Product Service. Search and category filtering use Search Service; API errors and empty results are shown separately rather than silently falling back to a local filter.
- Product records currently contain name, description, price, category and stock. The UI uses category-based placeholder photography because the Product schema does not yet store product image URLs.
- Registration, login and profile retrieval use Account Service. The access token is currently held in browser session storage; this is a learning-project implementation and should be reviewed before a public production launch.
- The cart is client-side demo state only. There is no Cart/Order service integration, payment provider, persisted cart, wishlist API or newsletter API yet. The UI must not claim that an order, payment, wishlist update or subscription has been completed.
- The frontend CI job is configured to run dependency installation, ESLint, the Vite production build and a Docker image build. Its result must be checked before merging. A successful CI run validates packaging, not the full browser-to-database flow.
