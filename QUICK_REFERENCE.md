# OpenClaw Quick Reference

Essential commands for day-to-day operations.

## 🚀 Deployment Commands

```bash
# Initial host setup (run once)
sudo ./scripts/setup_host.sh
sudo ./scripts/setup_host.sh --gpu  # For GPU support

# Deploy OpenClaw
./scripts/deploy.sh

# Deploy with local model (GPU)
docker compose -f docker-compose.yml -f docker-compose.local-model.yml up -d

# Verify installation
./scripts/verify.sh
```

## 📊 Service Management

```bash
# View all services
docker compose ps

# View logs
docker compose logs -f                    # All services
docker compose logs -f openclaw           # Specific service
docker compose logs --tail=100 openclaw   # Last 100 lines

# Restart services
docker compose restart                    # All services
docker compose restart openclaw           # Specific service

# Stop services
docker compose down                       # Stop all
docker compose stop openclaw              # Stop specific

# Start services
docker compose up -d                      # Start all
docker compose up -d openclaw             # Start specific

# Rebuild and restart
docker compose up -d --build --force-recreate
```

## 🔐 Skill Management

```bash
# List all skills
docker compose exec openclaw python3 /app/src/skill_allowlist.py list

# List by status
docker compose exec openclaw python3 /app/src/skill_allowlist.py list --status pending
docker compose exec openclaw python3 /app/src/skill_allowlist.py list --status approved

# Show skill details
docker compose exec openclaw python3 /app/src/skill_allowlist.py show SKILL_NAME

# Approve skill
docker compose exec openclaw python3 /app/src/skill_allowlist.py approve SKILL_NAME --reviewer YOUR_NAME

# Reject skill
docker compose exec openclaw python3 /app/src/skill_allowlist.py reject SKILL_NAME --reviewer YOUR_NAME

# Delete skill
docker compose exec openclaw python3 /app/src/skill_allowlist.py delete SKILL_NAME
```

## 🗄️ Database Operations

```bash
# Connect to PostgreSQL
docker compose exec postgres psql -U openclaw -d openclaw

# Common queries
docker compose exec postgres psql -U openclaw -d openclaw -c "
-- List all agents
SELECT name, type, status, total_executions FROM agents;

-- List approved skills
SELECT name, source, status FROM skills WHERE status='approved';

-- Recent executions
SELECT agent_id, task, status, execution_time_ms
FROM executions
ORDER BY created_at DESC
LIMIT 10;

-- Failed tasks
SELECT agent_id, task, error_message
FROM executions
WHERE status='failed'
ORDER BY created_at DESC
LIMIT 10;

-- Audit log (last 24 hours)
SELECT timestamp, agent_name, action, status
FROM audit_logs
WHERE timestamp > NOW() - INTERVAL '24 hours'
ORDER BY timestamp DESC;
"

# Database size
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT pg_size_pretty(pg_database_size('openclaw'));
"

# Vacuum database
docker compose exec postgres psql -U openclaw -d openclaw -c "VACUUM ANALYZE;"
```

## 📦 Backup & Restore

```bash
# Create backup
./scripts/backup.sh

# Create backup (automated, no prompts)
./scripts/backup.sh --auto

# List backups
ls -lh backups/

# Restore from backup
./scripts/backup.sh --restore backups/openclaw_backup_YYYYMMDD_HHMMSS.tar.gz

# Clean old backups (older than 30 days)
find backups/ -name "openclaw_backup_*.tar.gz" -type f -mtime +30 -delete
```

## 🔄 Updates

```bash
# Update to latest version
./scripts/update.sh

# Update to specific version
./scripts/update.sh --version v1.3.0

# Update without backup (not recommended)
./scripts/update.sh --skip-backup

# Check current version
grep OPENCLAW_VERSION .env
```

## 🐛 Debugging

```bash
# Real-time logs
docker compose logs -f

# Service health
docker compose ps
docker compose exec openclaw wget -q -O- http://localhost:3000/health

# Container resource usage
docker stats

# Disk usage
docker system df
docker volume ls

# Network connectivity
docker compose exec openclaw ping -c 3 postgres
docker compose exec openclaw ping -c 3 redis

# Environment variables
docker compose exec openclaw env | grep -E "POSTGRES|REDIS|API"

# Restart everything
docker compose down && docker compose up -d
```

## 📈 Monitoring

```bash
# Agent activity
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT
    a.name,
    a.total_executions,
    a.failed_executions,
    a.avg_execution_time_ms,
    a.last_active_at
FROM agents a
ORDER BY total_executions DESC;
"

# System metrics
docker stats --no-stream

# Audit log summary
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT
    date_trunc('hour', timestamp) as hour,
    action,
    COUNT(*) as count
FROM audit_logs
WHERE timestamp > NOW() - INTERVAL '24 hours'
GROUP BY hour, action
ORDER BY hour DESC, count DESC;
"

# Error rate
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT
    COUNT(*) FILTER (WHERE status='success') as success,
    COUNT(*) FILTER (WHERE status='failure') as failure,
    ROUND(100.0 * COUNT(*) FILTER (WHERE status='failure') / COUNT(*), 2) as error_rate_pct
FROM audit_logs
WHERE timestamp > NOW() - INTERVAL '1 hour';
"
```

## 🛡️ Security

```bash
# Check skill allowlist is enabled
grep SKILL_ALLOWLIST_ENABLED .env

# Check marketplace is disabled
grep SKILL_MARKETPLACE_ENABLED .env

# Review failed authentication attempts
docker compose logs caddy | grep -i "401\|403"

# Check firewall status
sudo ufw status

# Check fail2ban status
sudo fail2ban-client status

# View audit log
docker compose exec openclaw tail -f /var/log/openclaw/audit.log

# Suspicious activity (failed operations)
docker compose exec openclaw tail -f /var/log/openclaw/audit.log | jq 'select(.status=="failure")'
```

## 🌐 Network & DNS

```bash
# Test DNS resolution
nslookup YOUR_DOMAIN

# Test HTTP connection
curl -I http://YOUR_DOMAIN

# Test HTTPS connection
curl -I https://YOUR_DOMAIN

# Check certificate
openssl s_client -connect YOUR_DOMAIN:443 -servername YOUR_DOMAIN < /dev/null | openssl x509 -noout -dates

# Reload Caddy configuration
docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile

# View Caddy admin API
curl http://localhost:2019/config/
```

## 🖥️ GPU (Local Mode)

```bash
# Check GPU on host
nvidia-smi

# Check GPU in container
docker compose exec inference nvidia-smi

# View inference server logs
docker compose logs -f inference

# Check model loaded
docker compose logs inference | grep -i "model loaded\|llama"

# GPU memory usage
docker compose exec inference nvidia-smi --query-gpu=memory.used,memory.total --format=csv
```

## 🧹 Cleanup

```bash
# Stop and remove containers
docker compose down

# Remove volumes (DELETES DATA!)
docker compose down -v

# Clean Docker system
docker system prune -a

# Remove unused volumes
docker volume prune

# Remove unused images
docker image prune -a

# Clean logs (truncate)
truncate -s 0 $(docker inspect --format='{{.LogPath}}' openclaw-gateway)
```

## 📝 Configuration

```bash
# Edit environment
vim .env
docker compose up -d --force-recreate  # Apply changes

# Edit agent config
vim agents/research.yaml
docker compose restart openclaw agent-factory  # Apply changes

# Edit Caddyfile
vim Caddyfile
docker compose restart caddy  # Apply changes

# Generate new secrets
openssl rand -base64 32  # For passwords
openssl rand -hex 32     # For API keys
```

## 🔧 Agent Management

```bash
# Reinitialize agents
docker compose exec openclaw python3 /app/src/agent_factory.py --init

# Suspend an agent
docker compose exec postgres psql -U openclaw -d openclaw -c "
UPDATE agents SET status='suspended' WHERE name='AGENT_NAME';
"

# Activate an agent
docker compose exec postgres psql -U openclaw -d openclaw -c "
UPDATE agents SET status='active' WHERE name='AGENT_NAME';
"

# View agent workspace
docker run --rm -v openclaw-agent-workspaces:/data alpine ls -lah /data

# Clear agent workspace
docker run --rm -v openclaw-agent-workspaces:/data alpine rm -rf /data/AGENT_NAME/*
```

## 📊 Performance Tuning

```bash
# Increase concurrency
vim .env
# Set MAX_CONCURRENT_AGENTS=24
docker compose restart agent-factory

# Increase database pool
vim .env
# Set DB_POOL_MAX=20
docker compose restart openclaw

# Increase container resources
vim docker-compose.yml
# Edit resources.limits
docker compose up -d

# Clear Redis cache
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" FLUSHDB

# Database vacuum
docker compose exec postgres psql -U openclaw -d openclaw -c "VACUUM FULL;"
```

## 🆘 Emergency Commands

```bash
# Stop everything immediately
docker compose down

# Kill all containers
docker kill $(docker ps -q)

# Restore from backup (emergency)
docker compose down
./scripts/backup.sh --restore backups/LATEST_BACKUP.tar.gz
./scripts/deploy.sh

# Reset to factory state (DELETES ALL DATA!)
docker compose down -v
docker system prune -a --volumes -f
./scripts/deploy.sh
```

## 📱 One-Liners

```bash
# Total agents
docker compose exec postgres psql -U openclaw -d openclaw -t -c "SELECT COUNT(*) FROM agents;" | tr -d ' '

# Total executions today
docker compose exec postgres psql -U openclaw -d openclaw -t -c "SELECT COUNT(*) FROM executions WHERE created_at::date = CURRENT_DATE;" | tr -d ' '

# Error rate (last hour)
docker compose exec postgres psql -U openclaw -d openclaw -t -c "SELECT ROUND(100.0 * COUNT(*) FILTER (WHERE status='failure') / NULLIF(COUNT(*), 0), 2) FROM audit_logs WHERE timestamp > NOW() - INTERVAL '1 hour';" | tr -d ' '

# Disk space remaining
df -h / | awk 'NR==2 {print $4}'

# Memory usage
free -h | awk 'NR==2 {print $3 "/" $2}'

# Container count
docker ps -q | wc -l

# Image sizes
docker images --format "table {{.Repository}}\t{{.Size}}" | grep openclaw
```

---

**Bookmark this page for quick access to essential commands!** 🔖
