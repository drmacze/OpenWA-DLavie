#!/bin/bash
# OpenWA Development Startup Script
# Ensures all Docker services are running before starting the NestJS app
# Also handles auto-restart when the API shuts down (e.g. after config save)
# Uses pre-built dist/ so process.exit(0) fully exits node and the loop restarts it.

NETWORK="openwa-network"
DATA_DIR="$(pwd)/data"
mkdir -p "$DATA_DIR"

echo "[startup] Checking Docker services..."

# Ensure network exists
if ! docker network inspect "$NETWORK" >/dev/null 2>&1; then
  echo "[startup] Creating Docker network: $NETWORK"
  docker network create "$NETWORK"
fi

# Ensure volumes exist
docker volume create openwa_redis-data >/dev/null 2>&1 || true
docker volume create openwa_postgres-data >/dev/null 2>&1 || true
docker volume create openwa_minio-data >/dev/null 2>&1 || true

# Helper: ensure a container is running
ensure_container() {
  local NAME="$1"
  local STATUS
  STATUS=$(docker inspect --format='{{.State.Status}}' "$NAME" 2>/dev/null || echo "missing")

  if [ "$STATUS" = "running" ]; then
    echo "[startup] $NAME already running"
  elif [ "$STATUS" = "exited" ] || [ "$STATUS" = "created" ] || [ "$STATUS" = "paused" ]; then
    echo "[startup] Starting existing container: $NAME"
    docker start "$NAME"
  else
    echo "[startup] Creating container: $NAME"
    case "$NAME" in
      openwa-redis)
        docker run -d \
          --name openwa-redis \
          --network "$NETWORK" --network-alias redis \
          --restart unless-stopped \
          -l com.openwa.service=cache -l com.openwa.builtin=true \
          -v openwa_redis-data:/data \
          -p 127.0.0.1:6379:6379 \
          redis:7-alpine redis-server --appendonly yes
        ;;
      openwa-postgres)
        docker run -d \
          --name openwa-postgres \
          --network "$NETWORK" --network-alias postgres \
          --restart unless-stopped \
          -l com.openwa.service=database -l com.openwa.builtin=true \
          -v openwa_postgres-data:/var/lib/postgresql/data \
          -p 127.0.0.1:5432:5432 \
          -e POSTGRES_USER=openwa -e POSTGRES_PASSWORD=openwa -e POSTGRES_DB=openwa \
          postgres:16-alpine
        ;;
      openwa-minio)
        docker run -d \
          --name openwa-minio \
          --network "$NETWORK" --network-alias minio \
          --restart unless-stopped \
          -l com.openwa.service=storage -l com.openwa.builtin=true \
          -v openwa_minio-data:/data \
          -p 127.0.0.1:9000:9000 -p 127.0.0.1:9001:9001 \
          -e MINIO_ROOT_USER=minioadmin -e MINIO_ROOT_PASSWORD=minioadmin \
          minio/minio server /data --console-address :9001
        ;;
    esac
  fi
}

ensure_container openwa-redis
ensure_container openwa-postgres
ensure_container openwa-minio

# Wait for PostgreSQL to accept connections (up to 30s)
echo "[startup] Waiting for PostgreSQL..."
for i in $(seq 1 30); do
  if docker exec openwa-postgres pg_isready -U openwa >/dev/null 2>&1; then
    echo "[startup] PostgreSQL ready"
    break
  fi
  # Fallback: try TCP connect
  if timeout 1 bash -c 'cat < /dev/null > /dev/tcp/127.0.0.1/5432' 2>/dev/null; then
    echo "[startup] PostgreSQL port open"
    break
  fi
  sleep 1
done

# Run pending database migrations before starting the app
echo "[startup] Running database migrations..."
npm run migration:run:prod 2>&1 || echo "[startup] Migrations skipped (may already be up-to-date)"

echo "[startup] All services ready. Starting OpenWA API (auto-restart enabled)..."

# Start the dashboard in the background
(cd dashboard && node_modules/.bin/vite --host 0.0.0.0 --port 5000) &
DASHBOARD_PID=$!

# Build TypeScript before first run
if [ ! -f dist/main.js ]; then
  echo "[startup] Building TypeScript..."
  npm run build
fi

# Auto-restart loop using pre-built dist/main.js
# Unlike 'nest start --watch', 'node dist/main' fully exits when process.exit(0) is called,
# so the while loop regains control and can restart it immediately.
while true; do
  node dist/main
  EXIT_CODE=$?

  if ! kill -0 "$DASHBOARD_PID" 2>/dev/null; then
    echo "[startup] Dashboard exited. Shutting down."
    break
  fi

  echo "[startup] API exited (code $EXIT_CODE). Rebuilding and restarting in 2 seconds..."
  sleep 2

  # Rebuild TypeScript so any code changes take effect on restart
  npm run build 2>&1
done
