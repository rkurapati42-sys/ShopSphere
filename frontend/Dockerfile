# Build the React application with Node.js; Node is not included in the runtime image.
FROM node:22-alpine AS build
WORKDIR /app

COPY package*.json ./
RUN npm ci

COPY . .
RUN npm run build

# Serve the compiled static assets with an unprivileged Nginx runtime.
FROM nginxinc/nginx-unprivileged:1.29-alpine AS runtime
COPY --from=build /app/dist/ /usr/share/nginx/html/
COPY nginx/default.conf /etc/nginx/templates/default.conf.template
# Nginx validates the rendered configuration when the container starts.

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/healthz || exit 1
