#!/bin/bash
# =============================================================================
# OpenClaw Backup Script
# =============================================================================
# Backs up PostgreSQL database and critical data volumes

set -e

echo "======================================================================"
echo "OpenClaw Backup"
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

# Configuration
BACKUP_DIR=${BACKUP_DIR:-./backups}
RETENTION_DAYS=${BACKUP_RETENTION_DAYS:-30}
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_NAME="openclaw_backup_${TIMESTAMP}"

# Parse arguments
MODE="backup"
RESTORE_FILE=""

while [[ $# -gt 0 ]]; do
    case $1 in
        --restore)
            MODE="restore"
            RESTORE_FILE="$2"
            shift 2
            ;;
        --auto)
            # Automated mode (no prompts)
            AUTO_MODE=true
            shift
            ;;
        --help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Options:"
            echo "  --restore FILE    Restore from backup file"
            echo "  --auto            Run in automated mode (no prompts)"
            echo "  --help            Show this help message"
            echo ""
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Create backup directory
mkdir -p "$BACKUP_DIR"

# =============================================================================
# Backup Mode
# =============================================================================
if [ "$MODE" = "backup" ]; then
    echo "Creating backup: $BACKUP_NAME"
    echo ""

    BACKUP_PATH="$BACKUP_DIR/$BACKUP_NAME"
    mkdir -p "$BACKUP_PATH"

    echo -e "${GREEN}[1/5] Backing up PostgreSQL database...${NC}"
    docker compose exec -T postgres pg_dump \
        -U "$POSTGRES_USER" \
        -d "$POSTGRES_DB" \
        --clean \
        --if-exists \
        --create \
        > "$BACKUP_PATH/postgres.sql"

    echo "Database backup: $(du -h "$BACKUP_PATH/postgres.sql" | cut -f1)"

    echo -e "${GREEN}[2/5] Backing up OpenClaw data volume...${NC}"
    docker run --rm \
        -v openclaw-data:/data \
        -v "$PWD/$BACKUP_PATH":/backup \
        alpine \
        tar czf /backup/openclaw_data.tar.gz -C /data .

    echo "Data volume backup: $(du -h "$BACKUP_PATH/openclaw_data.tar.gz" | cut -f1)"

    echo -e "${GREEN}[3/5] Backing up agent workspaces...${NC}"
    docker run --rm \
        -v openclaw-agent-workspaces:/data \
        -v "$PWD/$BACKUP_PATH":/backup \
        alpine \
        tar czf /backup/agent_workspaces.tar.gz -C /data .

    echo "Workspaces backup: $(du -h "$BACKUP_PATH/agent_workspaces.tar.gz" | cut -f1)"

    echo -e "${GREEN}[4/5] Backing up audit logs...${NC}"
    docker run --rm \
        -v openclaw-audit-logs:/data \
        -v "$PWD/$BACKUP_PATH":/backup \
        alpine \
        tar czf /backup/audit_logs.tar.gz -C /data .

    echo "Audit logs backup: $(du -h "$BACKUP_PATH/audit_logs.tar.gz" | cut -f1)"

    echo -e "${GREEN}[5/5] Backing up configuration files...${NC}"
    cp .env "$BACKUP_PATH/env.backup"
    cp -r agents "$BACKUP_PATH/"
    cp -r config "$BACKUP_PATH/" 2>/dev/null || true

    # Create backup archive
    echo ""
    echo "Creating final backup archive..."
    cd "$BACKUP_DIR"
    tar czf "${BACKUP_NAME}.tar.gz" "$BACKUP_NAME"
    rm -rf "$BACKUP_NAME"

    BACKUP_SIZE=$(du -h "${BACKUP_NAME}.tar.gz" | cut -f1)

    echo ""
    echo "======================================================================"
    echo -e "${GREEN}Backup completed successfully!${NC}"
    echo "======================================================================"
    echo ""
    echo "Backup file: $BACKUP_DIR/${BACKUP_NAME}.tar.gz"
    echo "Backup size: $BACKUP_SIZE"
    echo ""

    # Cleanup old backups
    echo "Cleaning up backups older than $RETENTION_DAYS days..."
    find "$BACKUP_DIR" -name "openclaw_backup_*.tar.gz" -type f -mtime +$RETENTION_DAYS -delete
    echo "Done"
    echo ""

    echo "To restore this backup:"
    echo "  ./scripts/backup.sh --restore $BACKUP_DIR/${BACKUP_NAME}.tar.gz"
    echo ""

# =============================================================================
# Restore Mode
# =============================================================================
elif [ "$MODE" = "restore" ]; then
    if [ -z "$RESTORE_FILE" ]; then
        echo -e "${RED}Error: No backup file specified${NC}"
        echo "Usage: $0 --restore <backup-file>"
        exit 1
    fi

    if [ ! -f "$RESTORE_FILE" ]; then
        echo -e "${RED}Error: Backup file not found: $RESTORE_FILE${NC}"
        exit 1
    fi

    echo "Restoring from: $RESTORE_FILE"
    echo ""
    echo -e "${YELLOW}WARNING: This will replace all current data!${NC}"
    echo ""

    if [ "$AUTO_MODE" != true ]; then
        read -p "Continue with restore? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            echo "Restore cancelled"
            exit 0
        fi
    fi

    RESTORE_DIR=$(mktemp -d)
    echo "Extracting backup..."
    tar xzf "$RESTORE_FILE" -C "$RESTORE_DIR"

    BACKUP_CONTENTS=$(ls "$RESTORE_DIR")
    RESTORE_PATH="$RESTORE_DIR/$BACKUP_CONTENTS"

    echo -e "${GREEN}[1/5] Stopping services...${NC}"
    docker compose down || true

    echo -e "${GREEN}[2/5] Restoring PostgreSQL database...${NC}"
    docker compose up -d postgres
    sleep 10

    docker compose exec -T postgres psql \
        -U "$POSTGRES_USER" \
        -d postgres \
        < "$RESTORE_PATH/postgres.sql"

    echo -e "${GREEN}[3/5] Restoring OpenClaw data volume...${NC}"
    docker run --rm \
        -v openclaw-data:/data \
        -v "$RESTORE_PATH":/backup \
        alpine \
        sh -c "rm -rf /data/* && tar xzf /backup/openclaw_data.tar.gz -C /data"

    echo -e "${GREEN}[4/5] Restoring agent workspaces...${NC}"
    docker run --rm \
        -v openclaw-agent-workspaces:/data \
        -v "$RESTORE_PATH":/backup \
        alpine \
        sh -c "rm -rf /data/* && tar xzf /backup/agent_workspaces.tar.gz -C /data"

    echo -e "${GREEN}[5/5] Restoring audit logs...${NC}"
    docker run --rm \
        -v openclaw-audit-logs:/data \
        -v "$RESTORE_PATH":/backup \
        alpine \
        sh -c "rm -rf /data/* && tar xzf /backup/audit_logs.tar.gz -C /data"

    echo ""
    echo "Cleaning up..."
    rm -rf "$RESTORE_DIR"

    echo ""
    echo "======================================================================"
    echo -e "${GREEN}Restore completed successfully!${NC}"
    echo "======================================================================"
    echo ""
    echo "Start services with: ./scripts/deploy.sh"
    echo ""
fi
