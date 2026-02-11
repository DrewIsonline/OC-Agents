#!/bin/bash
# =============================================================================
# OpenClaw Container Entrypoint
# =============================================================================

set -e

echo "Starting OpenClaw Gateway..."

# Wait for database to be ready
echo "Waiting for PostgreSQL..."
until PGPASSWORD=$POSTGRES_PASSWORD psql -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c '\q' 2>/dev/null; do
  echo "PostgreSQL is unavailable - sleeping"
  sleep 2
done
echo "PostgreSQL is up!"

# Wait for Redis to be ready
echo "Waiting for Redis..."
until redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" ping 2>/dev/null | grep -q PONG; do
  echo "Redis is unavailable - sleeping"
  sleep 2
done
echo "Redis is up!"

# Run database migrations
echo "Running database migrations..."
pnpm run migrate || echo "Migration failed or not configured"

# Load agent configurations
echo "Loading agent configurations..."
python3 /app/src/agent_factory.py --init || echo "Agent factory initialization skipped"

# Start the application
echo "Starting OpenClaw application..."
exec node /app/dist/index.js
