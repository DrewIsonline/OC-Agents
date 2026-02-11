#!/bin/bash
# =============================================================================
# OpenClaw Update Script
# =============================================================================
# Updates OpenClaw to a new version with automatic backup and rollback support

set -e

echo "======================================================================"
echo "OpenClaw Update"
echo "======================================================================"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Change to script directory
cd "$(dirname "$0")/.."

# Check if .env exists
if [ ! -f .env ]; then
    echo -e "${RED}Error: .env file not found${NC}"
    exit 1
fi

# Load environment variables
set -a
source .env
set +a

# Parse arguments
NEW_VERSION=""
SKIP_BACKUP=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --version)
            NEW_VERSION="$2"
            shift 2
            ;;
        --skip-backup)
            SKIP_BACKUP=true
            shift
            ;;
        --help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Options:"
            echo "  --version VERSION    Update to specific version (e.g., v1.3.0)"
            echo "  --skip-backup        Skip pre-update backup"
            echo "  --help               Show this help message"
            echo ""
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Get current version
CURRENT_VERSION=${OPENCLAW_VERSION:-unknown}
echo "Current version: $CURRENT_VERSION"

if [ -n "$NEW_VERSION" ]; then
    echo "Target version: $NEW_VERSION"
else
    echo -e "${YELLOW}No version specified, will update to latest${NC}"
    NEW_VERSION="latest"
fi

# Confirm update
echo ""
read -p "Continue with update? (y/N): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Update cancelled"
    exit 0
fi

echo ""
echo -e "${GREEN}[1/8] Creating pre-update backup...${NC}"
if [ "$SKIP_BACKUP" = false ]; then
    ./scripts/backup.sh --auto
    if [ $? -ne 0 ]; then
        echo -e "${RED}Backup failed! Aborting update.${NC}"
        exit 1
    fi
else
    echo -e "${YELLOW}Skipping backup as requested${NC}"
fi

echo -e "${GREEN}[2/8] Pulling latest deployment code...${NC}"
git fetch origin
git pull origin main || echo "No git repository or already up to date"

echo -e "${GREEN}[3/8] Updating version in .env...${NC}"
if [ "$NEW_VERSION" != "latest" ]; then
    sed -i "s/^OPENCLAW_VERSION=.*/OPENCLAW_VERSION=$NEW_VERSION/" .env
    echo "Updated OPENCLAW_VERSION to $NEW_VERSION"
fi

echo -e "${GREEN}[4/8] Stopping current services...${NC}"
# Determine compose files based on mode
if [ "$DEPLOYMENT_MODE" = "local" ]; then
    COMPOSE_FILES="-f docker-compose.yml -f docker-compose.local-model.yml"
else
    COMPOSE_FILES="-f docker-compose.yml"
fi

docker compose $COMPOSE_FILES down

echo -e "${GREEN}[5/8] Pulling new Docker images...${NC}"
docker compose $COMPOSE_FILES pull

echo -e "${GREEN}[6/8] Rebuilding custom images...${NC}"
docker compose $COMPOSE_FILES build --no-cache

echo -e "${GREEN}[7/8] Starting updated services...${NC}"
docker compose $COMPOSE_FILES up -d

echo -e "${GREEN}[8/8] Waiting for services to be healthy...${NC}"
sleep 10

# Quick health check
TIMEOUT=120
ELAPSED=0
INTERVAL=5

while [ $ELAPSED -lt $TIMEOUT ]; do
    if docker compose $COMPOSE_FILES ps | grep -q "unhealthy"; then
        echo "Waiting for services... ($ELAPSED/$TIMEOUT seconds)"
        sleep $INTERVAL
        ELAPSED=$((ELAPSED + INTERVAL))
    else
        echo -e "${GREEN}Services are running!${NC}"
        break
    fi
done

if [ $ELAPSED -ge $TIMEOUT ]; then
    echo -e "${RED}Warning: Services may not be healthy${NC}"
    echo ""
    echo "To rollback, run:"
    echo "  1. docker compose $COMPOSE_FILES down"
    echo "  2. Restore from backup: ./scripts/backup.sh --restore <backup-file>"
    echo "  3. Update .env to previous version"
    echo "  4. ./scripts/deploy.sh"
    exit 1
fi

echo ""
echo "======================================================================"
echo -e "${GREEN}Update completed successfully!${NC}"
echo "======================================================================"
echo ""
echo "Updated from: $CURRENT_VERSION"
echo "Updated to:   $NEW_VERSION"
echo ""
echo "Run verification:"
echo "  ./scripts/verify.sh"
echo ""
echo "If you encounter issues, you can rollback:"
echo "  1. Stop services: docker compose down"
echo "  2. Restore backup: ./scripts/backup.sh --restore"
echo "  3. Update .env to: OPENCLAW_VERSION=$CURRENT_VERSION"
echo "  4. Redeploy: ./scripts/deploy.sh"
echo ""
