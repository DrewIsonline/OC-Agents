# Troubleshooting Guide

Common issues and solutions for OpenClaw deployment.

## Quick Diagnostics

Run these first to identify the problem:

```bash
# Overall health check
./scripts/verify.sh

# Container status
docker compose ps

# Recent logs
docker compose logs --tail=100

# System resources
docker stats --no-stream

# Disk space
df -h
docker system df
```

## Common Issues

### 1. Services Won't Start

#### Symptoms
```bash
$ docker compose ps
NAME                STATE
openclaw-gateway    Exited (1)
```

#### Diagnosis

```bash
# Check logs
docker compose logs openclaw

# Look for error messages
docker compose logs openclaw | grep -i error
```

#### Solutions

**Database connection failed**:
```bash
# Verify PostgreSQL is running
docker compose ps postgres

# Check PostgreSQL logs
docker compose logs postgres

# Restart PostgreSQL
docker compose restart postgres

# Wait and restart OpenClaw
sleep 10
docker compose restart openclaw
```

**Port already in use**:
```bash
# Find what's using the port
sudo lsof -i :3000

# Kill the process or change OpenClaw port in .env
kill -9 PID
```

**Environment variable missing**:
```bash
# Check .env exists
ls -la .env

# Validate required variables
grep -E "POSTGRES_PASSWORD|REDIS_PASSWORD|JWT_SECRET" .env

# If missing, copy from example and configure
cp .env.example .env
vim .env
```

**Docker Compose version issue**:
```bash
# Check version
docker compose version

# Should be v2.x.x
# If not, upgrade Docker Desktop or Docker CLI
```

### 2. Can't Access Web UI

#### Symptoms
- Browser shows "Connection refused"
- "This site can't be reached"
- Timeout

#### Diagnosis

```bash
# Check Caddy is running
docker compose ps caddy

# Check Caddy logs
docker compose logs caddy

# Test local connection
curl -I http://localhost

# Test from outside (if public)
curl -I http://YOUR_DROPLET_IP
```

#### Solutions

**Firewall blocking**:
```bash
# Check UFW status
sudo ufw status

# Ensure ports 80 and 443 are open
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw reload
```

**Caddy not healthy**:
```bash
# Restart Caddy
docker compose restart caddy

# Check Caddyfile syntax
docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile

# View detailed logs
docker compose logs -f caddy
```

**DNS not configured**:
```bash
# Verify DNS resolves
nslookup your-domain.com

# Should return your droplet IP
# If not, check DNS provider settings and wait for propagation
```

**Certificate issues**:
```bash
# Check Caddy logs for ACME errors
docker compose logs caddy | grep -i acme

# For localhost, self-signed is normal
# For public domain, ensure:
# 1. Domain resolves to your IP
# 2. Port 80 is accessible (for ACME challenge)
# 3. Email is set in .env (ADMIN_EMAIL)
```

### 3. Database Issues

#### Symptoms
- "relation does not exist" errors
- Authentication failures
- Connection timeouts

#### Diagnosis

```bash
# Check PostgreSQL is running
docker compose ps postgres

# Test connection
docker compose exec postgres pg_isready -U openclaw

# Check database exists
docker compose exec postgres psql -U openclaw -l

# Check tables
docker compose exec postgres psql -U openclaw -d openclaw -c "\dt"
```

#### Solutions

**Database not initialized**:
```bash
# Stop services
docker compose down

# Remove postgres volume
docker volume rm openclaw-postgres-data

# Restart (will reinitialize)
docker compose up -d postgres

# Wait for healthy
sleep 20

# Check initialization
docker compose exec postgres psql -U openclaw -d openclaw -c "SELECT COUNT(*) FROM skills;"
```

**Connection pool exhausted**:
```bash
# Check active connections
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT COUNT(*) FROM pg_stat_activity;
"

# Increase pool size in .env
vim .env
# Set DB_POOL_MAX=20 (or higher)

# Restart
docker compose restart openclaw
```

**Disk space full**:
```bash
# Check volume size
docker system df -v

# Clean up old data
docker compose exec postgres psql -U openclaw -d openclaw -c "
DELETE FROM audit_logs WHERE timestamp < NOW() - INTERVAL '90 days';
VACUUM FULL;
"

# Or increase disk size on droplet
```

### 4. Redis Issues

#### Symptoms
- Agent queue not processing
- "Redis connection refused"
- High latency

#### Diagnosis

```bash
# Check Redis is running
docker compose ps redis

# Test connection
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" ping

# Check memory usage
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" INFO memory

# Check queue length
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" LLEN agent:queue
```

#### Solutions

**Redis out of memory**:
```bash
# Check current memory
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" INFO memory | grep used_memory_human

# Increase memory limit in docker-compose.yml
vim docker-compose.yml
# Under redis service:
# memory: 2g  # Increase as needed

# Apply changes
docker compose up -d redis
```

**Connection refused**:
```bash
# Restart Redis
docker compose restart redis

# Check Redis config
docker compose exec redis cat /usr/local/etc/redis/redis.conf
```

**Queue stuck**:
```bash
# Check queue length
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" LLEN agent:queue

# Clear queue (careful!)
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" DEL agent:queue

# Restart agent factory
docker compose restart agent-factory
```

### 5. GPU Not Detected (Local Mode)

#### Symptoms
- Inference container fails to start
- "nvidia-smi: command not found"
- "Failed to initialize NVML"

#### Diagnosis

```bash
# Check GPU on host
nvidia-smi

# Check nvidia-container-toolkit
dpkg -l | grep nvidia-container-toolkit

# Check Docker can access GPU
docker run --rm --gpus all nvidia/cuda:12.1.0-base-ubuntu22.04 nvidia-smi
```

#### Solutions

**NVIDIA drivers not installed**:
```bash
# Install drivers
sudo apt-get update
sudo apt-get install -y nvidia-driver-525

# Reboot required
sudo reboot
```

**nvidia-container-toolkit not installed**:
```bash
# Run setup script with GPU flag
sudo ./scripts/setup_host.sh --gpu

# Reboot
sudo reboot
```

**Docker not configured for GPU**:
```bash
# Configure Docker runtime
sudo nvidia-ctk runtime configure --runtime=docker

# Restart Docker
sudo systemctl restart docker

# Test
docker run --rm --gpus all nvidia/cuda:12.1.0-base-ubuntu22.04 nvidia-smi
```

**GPU already in use**:
```bash
# Check what's using GPU
nvidia-smi

# Kill process or increase GPU count
# Or use different GPU with CUDA_VISIBLE_DEVICES
```

### 6. Agent Execution Failures

#### Symptoms
- Tasks stuck in "queued" status
- Tasks fail immediately
- "Skill not allowed" errors

#### Diagnosis

```bash
# Check agent-factory logs
docker compose logs agent-factory

# Check agent status
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT name, status, total_executions, failed_executions
FROM agents;
"

# Check skill allowlist
docker compose exec openclaw python3 /app/src/skill_allowlist.py list --status approved

# Check audit logs for errors
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT timestamp, agent_name, action, error_message
FROM audit_logs
WHERE status = 'failure'
ORDER BY timestamp DESC
LIMIT 20;
"
```

#### Solutions

**No approved skills**:
```bash
# List pending skills
docker compose exec openclaw python3 /app/src/skill_allowlist.py list --status pending

# Approve basic skills
docker compose exec openclaw python3 /app/src/skill_allowlist.py approve read_file --reviewer admin
docker compose exec openclaw python3 /app/src/skill_allowlist.py approve write_file --reviewer admin
docker compose exec openclaw python3 /app/src/skill_allowlist.py approve http_request --reviewer admin

# Restart agent factory
docker compose restart agent-factory
```

**Agent not registered**:
```bash
# Reinitialize agents
docker compose exec openclaw python3 /app/src/agent_factory.py --init

# Restart services
docker compose restart agent-factory openclaw
```

**Concurrency limit reached**:
```bash
# Check current concurrency
docker compose logs agent-factory | grep "concurrent"

# Increase limit in .env
vim .env
# Set MAX_CONCURRENT_AGENTS=24

# Restart
docker compose restart agent-factory
```

**Workspace permission issues**:
```bash
# Fix workspace permissions
docker run --rm -v openclaw-agent-workspaces:/workspace alpine \
  chown -R 1000:1000 /workspace

# Restart
docker compose restart openclaw agent-factory
```

### 7. Performance Issues

#### Symptoms
- Slow response times
- High CPU/memory usage
- Database queries timeout

#### Diagnosis

```bash
# Check resource usage
docker stats

# Check slow queries
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT query, calls, total_time, mean_time
FROM pg_stat_statements
ORDER BY mean_time DESC
LIMIT 10;
"

# Check container resource limits
docker compose config | grep -A 5 "resources:"
```

#### Solutions

**Increase resources**:
```bash
# Edit resource limits in docker-compose.yml
vim docker-compose.yml

# Under services -> openclaw:
deploy:
  resources:
    limits:
      cpus: '4'  # Increase
      memory: 8g  # Increase

# Apply changes
docker compose up -d
```

**Optimize database**:
```bash
# Vacuum and analyze
docker compose exec postgres psql -U openclaw -d openclaw -c "
VACUUM ANALYZE;
"

# Add indexes for common queries
docker compose exec postgres psql -U openclaw -d openclaw -c "
CREATE INDEX IF NOT EXISTS idx_executions_created_at ON executions(created_at DESC);
"
```

**Clear old data**:
```bash
# Archive old audit logs
docker compose exec postgres psql -U openclaw -d openclaw -c "
DELETE FROM audit_logs WHERE timestamp < NOW() - INTERVAL '30 days';
"

# Clear Redis cache
docker compose exec redis redis-cli -a "$REDIS_PASSWORD" FLUSHDB
```

**Upgrade droplet**:
```
1. Create backup: ./scripts/backup.sh
2. Resize droplet in DigitalOcean control panel
3. Reboot
4. Verify: ./scripts/verify.sh
```

### 8. Update/Upgrade Failures

#### Symptoms
- Update script fails
- Services unhealthy after update
- Data loss

#### Solutions

**Rollback**:
```bash
# Stop services
docker compose down

# Restore from backup
./scripts/backup.sh --restore backups/openclaw_backup_TIMESTAMP.tar.gz

# Revert version in .env
vim .env
# Change OPENCLAW_VERSION back to previous

# Redeploy
./scripts/deploy.sh

# Verify
./scripts/verify.sh
```

**Clean state**:
```bash
# Stop all services
docker compose down

# Remove containers (not volumes!)
docker compose rm -f

# Pull fresh images
docker compose pull

# Rebuild
docker compose build --no-cache

# Start
docker compose up -d
```

## Emergency Procedures

### Complete System Reset

**⚠️ WARNING**: This deletes ALL data!

```bash
# 1. Create final backup
./scripts/backup.sh

# 2. Stop all services
docker compose down

# 3. Remove all volumes
docker volume rm $(docker volume ls -q | grep openclaw)

# 4. Remove all images
docker rmi $(docker images -q | grep openclaw)

# 5. Clean Docker system
docker system prune -a --volumes -f

# 6. Redeploy from scratch
./scripts/deploy.sh
```

### Recover from Backup

```bash
# 1. List available backups
ls -lh backups/

# 2. Stop services
docker compose down

# 3. Restore
./scripts/backup.sh --restore backups/openclaw_backup_YYYYMMDD_HHMMSS.tar.gz

# 4. Start services
./scripts/deploy.sh

# 5. Verify
./scripts/verify.sh
```

## Getting Help

### Collect Diagnostic Information

Before asking for help, collect:

```bash
# 1. System info
uname -a > diagnostics.txt
docker version >> diagnostics.txt
docker compose version >> diagnostics.txt

# 2. Service status
docker compose ps >> diagnostics.txt

# 3. Recent logs (last 100 lines)
docker compose logs --tail=100 >> diagnostics.txt

# 4. Resource usage
docker stats --no-stream >> diagnostics.txt

# 5. Environment (sanitized)
grep -v "PASSWORD\|SECRET\|KEY" .env >> diagnostics.txt
```

### Support Channels

1. **GitHub Issues**: [openclaw-deploy/issues](https://github.com/yourusername/openclaw-deploy/issues)
2. **Documentation**: Check README.md, SECURITY.md, DEPLOYMENT.md
3. **Community**: Discord/Slack (if available)

### Reporting Bugs

Include:
- OpenClaw version (`grep OPENCLAW_VERSION .env`)
- Deployment mode (API or local)
- Operating system (`uname -a`)
- Docker version (`docker version`)
- Steps to reproduce
- Expected vs actual behavior
- Relevant logs
- Screenshots (if applicable)

---

**Still stuck? Don't hesitate to open an issue with your diagnostics!**
