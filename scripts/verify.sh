#!/bin/bash
# =============================================================================
# OpenClaw Verification Script
# =============================================================================
# Verifies that OpenClaw is running correctly

set -e

echo "======================================================================"
echo "OpenClaw Verification"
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
    echo -e "${RED}✗ .env file not found${NC}"
    exit 1
fi

# Load environment variables
set -a
source .env
set +a

PASSED=0
FAILED=0
WARNINGS=0

# Test function
test_check() {
    local name=$1
    local command=$2
    local expected=$3

    echo -n "Checking $name... "

    if eval "$command" &> /dev/null; then
        echo -e "${GREEN}✓ PASS${NC}"
        ((PASSED++))
    else
        echo -e "${RED}✗ FAIL${NC}"
        ((FAILED++))
    fi
}

echo ""
echo "Running verification checks..."
echo ""

# =============================================================================
# 1. Container Status
# =============================================================================
echo -e "${YELLOW}[1] Container Status${NC}"

CONTAINERS=("openclaw-caddy" "openclaw-gateway" "openclaw-postgres" "openclaw-redis" "openclaw-agent-factory")

if [ "$DEPLOYMENT_MODE" = "local" ]; then
    CONTAINERS+=("openclaw-inference")
fi

for container in "${CONTAINERS[@]}"; do
    test_check "$container running" "docker ps --filter name=$container --filter status=running | grep -q $container"
done

# Check health status
echo ""
echo -e "${YELLOW}[2] Health Checks${NC}"

for container in "${CONTAINERS[@]}"; do
    HEALTH=$(docker inspect --format='{{.State.Health.Status}}' $container 2>/dev/null || echo "no-healthcheck")

    echo -n "Checking $container health... "
    if [ "$HEALTH" = "healthy" ] || [ "$HEALTH" = "no-healthcheck" ]; then
        echo -e "${GREEN}✓ $HEALTH${NC}"
        ((PASSED++))
    else
        echo -e "${RED}✗ $HEALTH${NC}"
        ((FAILED++))
    fi
done

# =============================================================================
# 3. Network Connectivity
# =============================================================================
echo ""
echo -e "${YELLOW}[3] Network Connectivity${NC}"

# Test PostgreSQL connection
echo -n "Checking PostgreSQL connection... "
if docker compose exec -T postgres pg_isready -U "$POSTGRES_USER" &> /dev/null; then
    echo -e "${GREEN}✓ PASS${NC}"
    ((PASSED++))
else
    echo -e "${RED}✗ FAIL${NC}"
    ((FAILED++))
fi

# Test Redis connection
echo -n "Checking Redis connection... "
if docker compose exec -T redis redis-cli -a "$REDIS_PASSWORD" ping | grep -q PONG; then
    echo -e "${GREEN}✓ PASS${NC}"
    ((PASSED++))
else
    echo -e "${RED}✗ FAIL${NC}"
    ((FAILED++))
fi

# =============================================================================
# 4. HTTP Endpoints
# =============================================================================
echo ""
echo -e "${YELLOW}[4] HTTP Endpoints${NC}"

# Test health endpoint (internal)
echo -n "Checking OpenClaw health endpoint... "
if docker compose exec -T openclaw wget -q -O- http://localhost:3000/health &> /dev/null; then
    echo -e "${GREEN}✓ PASS${NC}"
    ((PASSED++))
else
    echo -e "${RED}✗ FAIL${NC}"
    ((FAILED++))
fi

# Test Caddy admin API
echo -n "Checking Caddy admin API... "
if docker compose exec -T caddy wget -q -O- http://localhost:2019/ &> /dev/null; then
    echo -e "${GREEN}✓ PASS${NC}"
    ((PASSED++))
else
    echo -e "${RED}✗ FAIL${NC}"
    ((FAILED++))
fi

# Test external HTTPS (if not localhost)
if [ "$DOMAIN" != "localhost" ]; then
    echo -n "Checking HTTPS access ($DOMAIN)... "
    if curl -f -s -k https://$DOMAIN/health &> /dev/null; then
        echo -e "${GREEN}✓ PASS${NC}"
        ((PASSED++))
    else
        echo -e "${YELLOW}⚠ WARNING (may be normal if DNS not configured)${NC}"
        ((WARNINGS++))
    fi
fi

# =============================================================================
# 5. Database
# =============================================================================
echo ""
echo -e "${YELLOW}[5] Database Verification${NC}"

# Check tables exist
echo -n "Checking database tables... "
TABLES=$(docker compose exec -T postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -t -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public';" 2>/dev/null | tr -d ' ')

if [ "$TABLES" -gt 0 ]; then
    echo -e "${GREEN}✓ PASS ($TABLES tables)${NC}"
    ((PASSED++))
else
    echo -e "${RED}✗ FAIL (no tables found)${NC}"
    ((FAILED++))
fi

# Check agents registered
echo -n "Checking registered agents... "
AGENT_COUNT=$(docker compose exec -T postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -t -c "SELECT COUNT(*) FROM agents;" 2>/dev/null | tr -d ' ') || AGENT_COUNT=0

if [ "$AGENT_COUNT" -gt 0 ]; then
    echo -e "${GREEN}✓ PASS ($AGENT_COUNT agents)${NC}"
    ((PASSED++))
else
    echo -e "${YELLOW}⚠ WARNING (no agents registered yet)${NC}"
    ((WARNINGS++))
fi

# Check skills registered
echo -n "Checking skill allowlist... "
SKILL_COUNT=$(docker compose exec -T postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -t -c "SELECT COUNT(*) FROM skills WHERE status='approved';" 2>/dev/null | tr -d ' ') || SKILL_COUNT=0

if [ "$SKILL_COUNT" -gt 0 ]; then
    echo -e "${GREEN}✓ PASS ($SKILL_COUNT approved skills)${NC}"
    ((PASSED++))
else
    echo -e "${YELLOW}⚠ WARNING (no approved skills)${NC}"
    ((WARNINGS++))
fi

# =============================================================================
# 6. Volumes
# =============================================================================
echo ""
echo -e "${YELLOW}[6] Data Volumes${NC}"

VOLUMES=("openclaw-data" "openclaw-agent-workspaces" "openclaw-postgres-data" "openclaw-redis-data" "openclaw-audit-logs")

for volume in "${VOLUMES[@]}"; do
    echo -n "Checking volume $volume... "
    if docker volume inspect $volume &> /dev/null; then
        echo -e "${GREEN}✓ EXISTS${NC}"
        ((PASSED++))
    else
        echo -e "${RED}✗ MISSING${NC}"
        ((FAILED++))
    fi
done

# =============================================================================
# 7. GPU (if local mode)
# =============================================================================
if [ "$DEPLOYMENT_MODE" = "local" ]; then
    echo ""
    echo -e "${YELLOW}[7] GPU Verification${NC}"

    echo -n "Checking GPU visibility in inference container... "
    if docker compose exec -T inference nvidia-smi &> /dev/null; then
        echo -e "${GREEN}✓ PASS${NC}"
        ((PASSED++))
    else
        echo -e "${RED}✗ FAIL${NC}"
        ((FAILED++))
    fi

    echo -n "Checking model loaded... "
    # This is a placeholder - actual check depends on inference server API
    if docker compose logs inference | grep -q "Model loaded" || docker compose logs inference | grep -q "llama"; then
        echo -e "${GREEN}✓ PASS${NC}"
        ((PASSED++))
    else
        echo -e "${YELLOW}⚠ WARNING (check logs)${NC}"
        ((WARNINGS++))
    fi
fi

# =============================================================================
# 8. Security
# =============================================================================
echo ""
echo -e "${YELLOW}[8] Security Verification${NC}"

# Check skill allowlist is enabled
echo -n "Checking skill allowlist enabled... "
if [ "$SKILL_ALLOWLIST_ENABLED" = "true" ]; then
    echo -e "${GREEN}✓ ENABLED${NC}"
    ((PASSED++))
else
    echo -e "${RED}✗ DISABLED (security risk!)${NC}"
    ((FAILED++))
fi

# Check marketplace is disabled
echo -n "Checking marketplace disabled... "
if [ "$SKILL_MARKETPLACE_ENABLED" = "false" ]; then
    echo -e "${GREEN}✓ DISABLED${NC}"
    ((PASSED++))
else
    echo -e "${RED}✗ ENABLED (security risk!)${NC}"
    ((FAILED++))
fi

# Check audit logging
echo -n "Checking audit logging enabled... "
if [ "$AUDIT_LOG_ENABLED" = "true" ]; then
    echo -e "${GREEN}✓ ENABLED${NC}"
    ((PASSED++))
else
    echo -e "${YELLOW}⚠ DISABLED${NC}"
    ((WARNINGS++))
fi

# Check default passwords
echo -n "Checking for default passwords... "
if [ "$BASIC_AUTH_PASSWORD" = "changeme_secure_password_here" ] || \
   [ "$POSTGRES_PASSWORD" = "changeme_secure_db_password" ] || \
   [ "$REDIS_PASSWORD" = "changeme_secure_redis_password" ]; then
    echo -e "${RED}✗ DEFAULT PASSWORDS DETECTED (security risk!)${NC}"
    ((FAILED++))
else
    echo -e "${GREEN}✓ PASS${NC}"
    ((PASSED++))
fi

# =============================================================================
# Summary
# =============================================================================
echo ""
echo "======================================================================"
echo "Verification Summary"
echo "======================================================================"
echo ""
echo -e "${GREEN}Passed:   $PASSED${NC}"
echo -e "${YELLOW}Warnings: $WARNINGS${NC}"
echo -e "${RED}Failed:   $FAILED${NC}"
echo ""

if [ $FAILED -eq 0 ]; then
    echo -e "${GREEN}✓ All critical checks passed!${NC}"

    if [ $WARNINGS -gt 0 ]; then
        echo -e "${YELLOW}Note: Some warnings detected. Review above for details.${NC}"
    fi

    echo ""
    echo "OpenClaw is running correctly!"
    echo "Access it at: https://$DOMAIN"
    echo ""
    exit 0
else
    echo -e "${RED}✗ Some checks failed. Please review the errors above.${NC}"
    echo ""
    echo "Troubleshooting:"
    echo "  - Check container logs: docker compose logs"
    echo "  - Check container status: docker compose ps"
    echo "  - Restart services: docker compose restart"
    echo ""
    exit 1
fi
