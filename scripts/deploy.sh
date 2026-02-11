#!/bin/bash
# =============================================================================
# OpenClaw Deployment Script
# =============================================================================
# Deploys OpenClaw stack using Docker Compose

set -e

echo "======================================================================"
echo "OpenClaw Deployment"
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
    echo "Please copy .env.example to .env and configure it:"
    echo "  cp .env.example .env"
    echo "  vim .env"
    exit 1
fi

# Load environment variables
set -a
source .env
set +a

# Validate required variables
REQUIRED_VARS=(
    "DOMAIN"
    "POSTGRES_PASSWORD"
    "REDIS_PASSWORD"
    "JWT_SECRET"
    "INTERNAL_API_KEY"
)

echo -e "${GREEN}[1/7] Validating configuration...${NC}"
MISSING_VARS=()
for var in "${REQUIRED_VARS[@]}"; do
    if [ -z "${!var}" ]; then
        MISSING_VARS+=("$var")
    fi
done

if [ ${#MISSING_VARS[@]} -gt 0 ]; then
    echo -e "${RED}Error: Missing required environment variables:${NC}"
    for var in "${MISSING_VARS[@]}"; do
        echo "  - $var"
    done
    exit 1
fi

# Check deployment mode
if [ "$DEPLOYMENT_MODE" = "local" ]; then
    echo -e "${YELLOW}Deploying in LOCAL MODEL mode (GPU required)${NC}"
    COMPOSE_FILES="-f docker-compose.yml -f docker-compose.local-model.yml"

    # Verify nvidia-docker is available
    if ! docker run --rm --gpus all nvidia/cuda:12.1.0-base-ubuntu22.04 nvidia-smi &> /dev/null; then
        echo -e "${RED}Error: GPU not available or nvidia-container-toolkit not installed${NC}"
        echo "Run setup_host.sh with --gpu flag to install GPU support"
        exit 1
    fi
else
    echo -e "${GREEN}Deploying in API mode${NC}"
    COMPOSE_FILES="-f docker-compose.yml"

    # Validate API keys
    if [ -z "$ANTHROPIC_API_KEY" ] && [ -z "$OPENAI_API_KEY" ]; then
        echo -e "${RED}Error: At least one API key (ANTHROPIC_API_KEY or OPENAI_API_KEY) is required${NC}"
        exit 1
    fi
fi

echo -e "${GREEN}[2/7] Creating required directories...${NC}"
mkdir -p backups logs

echo -e "${GREEN}[3/7] Pulling Docker images...${NC}"
docker compose $COMPOSE_FILES pull

echo -e "${GREEN}[4/7] Building custom images...${NC}"
docker compose $COMPOSE_FILES build --no-cache

echo -e "${GREEN}[5/7] Starting services...${NC}"
docker compose $COMPOSE_FILES up -d

echo -e "${GREEN}[6/7] Waiting for services to be healthy...${NC}"
echo "This may take a few minutes..."

# Wait for services with timeout
TIMEOUT=300
ELAPSED=0
INTERVAL=5

while [ $ELAPSED -lt $TIMEOUT ]; do
    UNHEALTHY=$(docker compose $COMPOSE_FILES ps --format json | jq -r 'select(.Health != "healthy" and .Health != "") | .Service' | wc -l)

    if [ "$UNHEALTHY" -eq 0 ]; then
        echo -e "${GREEN}All services are healthy!${NC}"
        break
    fi

    echo "Waiting for services to become healthy... ($ELAPSED/$TIMEOUT seconds)"
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

if [ $ELAPSED -ge $TIMEOUT ]; then
    echo -e "${YELLOW}Warning: Some services may not be healthy yet${NC}"
    echo "Check status with: docker compose ps"
fi

echo -e "${GREEN}[7/7] Running initialization...${NC}"
# Initialize agents
docker compose $COMPOSE_FILES exec -T openclaw python3 /app/src/agent_factory.py --init || echo "Agent initialization will run on first start"

echo ""
echo "======================================================================"
echo -e "${GREEN}OpenClaw deployed successfully!${NC}"
echo "======================================================================"
echo ""
echo "Access your OpenClaw instance at: https://$DOMAIN"
echo ""
echo "Useful commands:"
echo "  View logs:           docker compose logs -f"
echo "  View status:         docker compose ps"
echo "  Stop services:       docker compose down"
echo "  Restart services:    docker compose restart"
echo "  Manage skills:       docker compose exec openclaw python3 /app/src/skill_allowlist.py list"
echo ""
echo "Run the verification script to check everything:"
echo "  ./scripts/verify.sh"
echo ""
