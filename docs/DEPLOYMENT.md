# Detailed Deployment Guide

This guide provides step-by-step instructions for deploying OpenClaw on DigitalOcean.

## Table of Contents

1. [DigitalOcean Setup](#digitalocean-setup)
2. [DNS Configuration](#dns-configuration)
3. [Initial Server Setup](#initial-server-setup)
4. [OpenClaw Deployment](#openclaw-deployment)
5. [First Login](#first-login)
6. [Creating Your First Agent Job](#creating-your-first-agent-job)

## DigitalOcean Setup

### 1. Create a Droplet

1. Log in to [DigitalOcean](https://cloud.digitalocean.com)
2. Click **Create** → **Droplets**
3. Configure:

   **Distribution**: Ubuntu 22.04 LTS

   **Plan**:
   - API Mode: Basic - 4 GB RAM, 2 vCPUs ($24/mo)
   - Local Model Mode: CPU-Optimized - 8 GB RAM, 4 vCPUs, GPU ($48/mo+)

   **Datacenter**: Choose closest to your users

   **Authentication**:
   - SSH Key (recommended) - Upload your public key
   - Or Password (less secure)

   **Hostname**: `openclaw-production`

   **Tags**: `openclaw`, `production`

4. Click **Create Droplet**

### 2. Note Your Droplet IP

After creation, note your droplet's IP address (e.g., `159.89.123.45`)

### 3. SSH Access

```bash
ssh root@YOUR_DROPLET_IP
```

If using password, you'll be prompted to change it on first login.

## DNS Configuration

### Option 1: DigitalOcean DNS

1. Go to **Networking** → **Domains**
2. Click **Add Domain**
3. Enter your domain: `openclaw.yourcompany.com`
4. Add an A record:
   - Hostname: `@` (or subdomain like `openclaw`)
   - Will direct to: Select your droplet
   - TTL: 3600

### Option 2: External DNS Provider

Add an A record with your DNS provider:

```
Type: A
Name: openclaw (or @ for root domain)
Value: YOUR_DROPLET_IP
TTL: 3600
```

### Verify DNS Propagation

```bash
# From your local machine
nslookup openclaw.yourcompany.com

# Should return your droplet IP
```

DNS propagation can take up to 24 hours but usually completes in minutes.

## Initial Server Setup

### 1. Clone Repository

```bash
cd /opt
git clone https://github.com/yourusername/openclaw-deploy.git
cd openclaw-deploy
```

### 2. Run Host Setup

**For API Mode** (no GPU):
```bash
sudo ./scripts/setup_host.sh
```

**For Local Model Mode** (with GPU):
```bash
sudo ./scripts/setup_host.sh --gpu
```

The setup script will:
- Update system packages
- Install Docker and Docker Compose
- Configure UFW firewall
- Set up fail2ban
- Enable automatic security updates
- (Optional) Install NVIDIA drivers and container toolkit

**⚠️ Important**: If GPU drivers were installed, reboot:
```bash
sudo reboot
```

Wait 2 minutes, then reconnect:
```bash
ssh root@YOUR_DROPLET_IP
cd /opt/openclaw-deploy
```

### 3. Verify Docker

```bash
docker --version
# Should show: Docker version 24.x.x

docker compose version
# Should show: Docker Compose version v2.x.x
```

For GPU mode:
```bash
nvidia-smi
# Should show your GPU
```

## OpenClaw Deployment

### 1. Configure Environment

```bash
cp .env.example .env
vim .env
```

**Minimal production configuration**:

```bash
# Domain
DOMAIN=openclaw.yourcompany.com
ADMIN_EMAIL=admin@yourcompany.com

# Deployment mode
DEPLOYMENT_MODE=api  # or 'local' for GPU mode

# Security (CHANGE THESE!)
BASIC_AUTH_USER=admin
BASIC_AUTH_PASSWORD=$(openssl rand -base64 32)
JWT_SECRET=$(openssl rand -hex 32)
INTERNAL_API_KEY=$(openssl rand -hex 32)

# Database
POSTGRES_PASSWORD=$(openssl rand -base64 32)
REDIS_PASSWORD=$(openssl rand -base64 32)

# API Keys (for API mode)
ANTHROPIC_API_KEY=sk-ant-your-actual-key-here
```

Save the file (`:wq` in vim).

**⚠️ IMPORTANT**: Save your passwords securely! You'll need `BASIC_AUTH_USER` and `BASIC_AUTH_PASSWORD` to log in.

### 2. Deploy OpenClaw

```bash
./scripts/deploy.sh
```

This will take 5-10 minutes on first run. You'll see:

```
======================================================================
OpenClaw Deployment
======================================================================

[1/7] Validating configuration...
[2/7] Creating required directories...
[3/7] Pulling Docker images...
[4/7] Building custom images...
[5/7] Building custom images...
[6/7] Waiting for services to be healthy...
[7/7] Running initialization...

======================================================================
OpenClaw deployed successfully!
======================================================================
```

### 3. Verify Deployment

```bash
./scripts/verify.sh
```

Expected output:

```
======================================================================
Verification Summary
======================================================================

Passed:   45
Warnings: 0
Failed:   0

✓ All critical checks passed!
```

If any checks fail, see [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

### 4. Check Services

```bash
docker compose ps
```

All services should show `Up` and `healthy`:

```
NAME                   STATUS
openclaw-caddy         Up (healthy)
openclaw-gateway       Up (healthy)
openclaw-postgres      Up (healthy)
openclaw-redis         Up (healthy)
openclaw-agent-factory Up
```

## First Login

### 1. Access Web UI

Open your browser and navigate to:

```
https://openclaw.yourcompany.com
```

**⚠️ Note**: If using `localhost` for testing, you'll see a browser warning about self-signed certificate. Click "Advanced" and "Proceed" (this is safe for local testing).

### 2. Enter Credentials

When prompted, enter:
- **Username**: Value of `BASIC_AUTH_USER` from .env
- **Password**: Value of `BASIC_AUTH_PASSWORD` from .env

### 3. Dashboard

You should see the OpenClaw dashboard with:
- List of available agents (12 pre-configured)
- System status
- Recent activity

## Creating Your First Agent Job

### Via Web UI

1. **Select an Agent**: Choose "Research" from the agent list
2. **Create Task**:
   - Task: "Research the latest developments in AI safety"
   - Priority: Normal
   - Max execution time: 300 seconds
3. **Submit**: Click "Execute"
4. **Monitor**: Watch progress in real-time
5. **Results**: View output, files created, and audit logs

### Via API

```bash
# Get auth token
TOKEN=$(curl -X POST https://openclaw.yourcompany.com/api/auth/login \
  -u "$BASIC_AUTH_USER:$BASIC_AUTH_PASSWORD" \
  -H "Content-Type: application/json" \
  -d '{}' | jq -r '.token')

# Create agent task
curl -X POST https://openclaw.yourcompany.com/api/tasks \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "agent_name": "research",
    "task": "Research the latest developments in AI safety",
    "max_execution_time": 300
  }'

# Get task status
curl -X GET https://openclaw.yourcompany.com/api/tasks/TASK_ID \
  -H "Authorization: Bearer $TOKEN"
```

### Via CLI (in container)

```bash
# Execute interactively
docker compose exec openclaw openclaw-cli execute \
  --agent research \
  --task "Research the latest developments in AI safety"

# View results
docker compose exec openclaw openclaw-cli status TASK_ID
```

## Next Steps

### 1. Customize Agents

Edit agent configurations in `agents/` directory:

```bash
vim agents/research.yaml
```

Modify:
- Allowed domains
- Skills
- System prompt
- Resource limits

Restart to apply changes:
```bash
docker compose restart openclaw agent-factory
```

### 2. Set Up Backups

Configure automated daily backups:

```bash
# Edit crontab
crontab -e

# Add daily backup at 2 AM
0 2 * * * cd /opt/openclaw-deploy && ./scripts/backup.sh --auto
```

### 3. Configure Monitoring

Set up monitoring for:
- Container health
- Resource usage
- Audit log anomalies
- Failed tasks

Options:
- Prometheus + Grafana
- Datadog
- New Relic
- Cloud provider monitoring

### 4. Review Security

Follow the [Security Guide](../SECURITY.md):

- [ ] Review skill allowlist
- [ ] Set up audit log monitoring
- [ ] Configure alerts
- [ ] Test backup restore
- [ ] Document secrets
- [ ] Train team on security procedures

### 5. Scale (Optional)

For higher load:

1. **Vertical scaling**: Resize your droplet (more CPU/RAM)
2. **Horizontal scaling**: Add worker nodes (future feature)
3. **Database scaling**: Switch to managed PostgreSQL
4. **Caching**: Tune Redis configuration

## Maintenance

### Daily
- Monitor audit logs for anomalies
- Check system health (`docker compose ps`)

### Weekly
- Review agent execution metrics
- Check disk usage
- Review skill approval queue

### Monthly
- Update Docker images
- Review and rotate secrets (if policy requires)
- Test backup restore procedure
- Security scan with `docker scan`

### Quarterly
- Review agent configurations
- Audit user access
- Update documentation
- Conduct security assessment

---

**Congratulations! Your OpenClaw deployment is ready for production use.**

For issues, see [TROUBLESHOOTING.md](TROUBLESHOOTING.md) or open a GitHub issue.
