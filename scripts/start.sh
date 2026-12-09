#!/usr/bin/env bash
set -Eeuo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

command -v docker >/dev/null 2>&1 || { echo "Docker CLI is required. Start Docker in WSL." >&2; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "Docker Compose v2 is required." >&2; exit 1; }
command -v curl >/dev/null 2>&1 && command -v openssl >/dev/null 2>&1 || { echo "Install curl and openssl: sudo apt-get install -y curl openssl" >&2; exit 1; }

if [[ -f .env ]] && grep -q 'replace-with' .env; then
  echo ".env still contains example placeholders. Remove .env and rerun this script, or replace every placeholder with a strong local value." >&2
  exit 1
fi

if [[ ! -f .env ]]; then
  echo "Creating local credentials in .env..."
  umask 077
  cat > .env <<EOF
DB_USERNAME=shopsphere
DB_PASSWORD=$(openssl rand -hex 24)
JWT_SECRET=$(openssl rand -hex 32)
RABBITMQ_USERNAME=shopsphere
RABBITMQ_PASSWORD=$(openssl rand -hex 24)
EOF
  chmod 600 .env
fi
chmod 600 .env

echo "Validating Compose configuration..."
docker compose config --quiet
echo "Building and starting the full ShopSphere stack..."
docker compose up --build --detach --wait --wait-timeout 600

wait_for() {
  local url="$1" name="$2" attempt=0
  echo "Waiting for $name..."
  until curl --silent --show-error --fail "$url" >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    if (( attempt >= 90 )); then
      echo "Timed out waiting for $name. Recent logs:" >&2
      docker compose logs --tail=80 "$name" >&2 || true
      exit 1
    fi
    sleep 5
  done
  echo "$name is healthy."
}
wait_for http://127.0.0.1:8080/health/account account-service
wait_for http://127.0.0.1:8080/health/product product-service
wait_for http://127.0.0.1:8080/health/search search-service

catalog="$(curl --silent --show-error --fail http://127.0.0.1:8080/api/products)"
if [[ "$catalog" == "[]" ]]; then
  echo "Seeding the empty catalogue with starter products..."
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Studio Wireless Headphones","description":"Comfortable wireless audio for work and everyday listening.","price":2499.00,"category":"Electronics","stock":25}' >/dev/null
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Everyday Smart Watch","description":"A clean everyday smartwatch with activity tracking.","price":3999.00,"category":"Electronics","stock":18}' >/dev/null
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Portable Bluetooth Speaker","description":"Compact speaker for music at home and on the move.","price":1799.00,"category":"Electronics","stock":30}' >/dev/null
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Classic Everyday Sneakers","description":"Versatile everyday sneakers with a comfortable fit.","price":2299.00,"category":"Fashion","stock":20}' >/dev/null
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Urban Carry Backpack","description":"A practical backpack for commuting and daily essentials.","price":1499.00,"category":"Fashion","stock":24}' >/dev/null
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Minimal Desk Lamp","description":"Warm, focused lighting for your desk or bedside.","price":1299.00,"category":"Home","stock":15}' >/dev/null
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Ceramic Planter Set","description":"A simple planter set to bring greenery indoors.","price":899.00,"category":"Home","stock":40}' >/dev/null
  curl -fsS -X POST http://127.0.0.1:8080/api/products -H 'Content-Type: application/json' -d '{"name":"Wooden Desk Organizer","description":"Keep everyday desk accessories neatly arranged.","price":699.00,"category":"Home","stock":32}' >/dev/null
fi

echo
echo "ShopSphere is running: http://localhost:8080"
echo "RabbitMQ console: http://localhost:15672 (credentials are in .env)"
echo "Status: ./scripts/status.sh | Logs: ./scripts/logs.sh | Stop: ./scripts/stop.sh"
