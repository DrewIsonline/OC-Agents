# DigitalOcean Quick Setup Guide

Step-by-step guide to deploy OC-Agents on your DigitalOcean project.

## 📍 Your DigitalOcean Project

**Project URL**: https://cloud.digitalocean.com/projects/423e88c6-9eb6-4cef-9222-506248c8b001

## 🚀 One-Command Deploy (Coming Soon)

Once your OC-Agents code is ready, you'll be able to deploy with one click using the DigitalOcean App Platform or Marketplace.

## 📦 Manual Deployment (Available Now)

### Step 1: Create a Droplet

1. **Go to your project**:
   https://cloud.digitalocean.com/projects/423e88c6-9eb6-4cef-9222-506248c8b001/resources

2. **Click "Create" → "Droplets"**

3. **Configure Droplet**:
   ```
   Distribution:  Ubuntu 22.04 (LTS) x64
   Plan:          Basic
   CPU Options:   Regular

   For API Mode (recommended):
   - 4 GB RAM / 2 vCPUs / 80 GB SSD ($24/mo)

   For Local Model Mode (GPU):
   - GPU Droplet (contact DigitalOcean for availability)
   - Or use CPU-Optimized 8 GB / 4 vCPUs ($48/mo)

   Datacenter:    Choose closest to your users
                  (NYC, SFO, TOR, LON, FRA, etc.)

   Additional:    ✅ Monitoring (free)
                  ✅ IPv6

   Authentication: SSH Key (recommended)
                  - Add your SSH key or create new

   Hostname:      oc-agents-prod

   Tags:          oc-agents, production, agent-system
   ```

4. **Click "Create Droplet"**

5. **Wait ~60 seconds** for droplet to provision

6. **Note your IP address** (e.g., 157.230.123.45)

### Step 2: Configure DNS

**Option A: DigitalOcean DNS (Recommended)**

1. Go to **Networking → Domains**
2. Click **Add Domain**
3. Enter your domain: `yourdomain.com`
4. Add A Record:
   ```
   Hostname: oc-agents (or @ for root domain)
   Will direct to: [Select your droplet]
   TTL: 3600
   ```
5. Update your domain registrar to use DigitalOcean nameservers:
   ```
   ns1.digitalocean.com
   ns2.digitalocean.com
   ns3.digitalocean.com
   ```

**Option B: External DNS Provider**

Add an A record with your DNS provider:
```
Type:  A
Name:  oc-agents (or your subdomain)
Value: YOUR_DROPLET_IP
TTL:   3600
```

**Verify DNS**:
```bash
# Wait 5-10 minutes, then test:
nslookup oc-agents.yourdomain.com
# Should return your droplet IP
```

### Step 3: Initial Server Setup

1. **SSH to your droplet**:
   ```bash
   ssh root@YOUR_DROPLET_IP
   ```

2. **Clone deployment repository**:
   ```bash
   cd /opt
   git clone <your-deployment-repo-url> oc-agents-deploy
   cd oc-agents-deploy
   ```

3. **Run host setup**:
   ```bash
   # For API mode (no GPU)
   sudo ./scripts/setup_host.sh

   # For local model mode (with GPU)
   sudo ./scripts/setup_host.sh --gpu
   ```

   This will:
   - ✅ Install Docker & Docker Compose
   - ✅ Configure UFW firewall
   - ✅ Set up fail2ban
   - ✅ Enable automatic security updates
   - ✅ (Optional) Install NVIDIA GPU support

4. **Reboot if GPU drivers were installed**:
   ```bash
   sudo reboot
   # Wait 2 minutes, then reconnect
   ssh root@YOUR_DROPLET_IP
   cd /opt/oc-agents-deploy
   ```

### Step 4: Configure Environment

1. **Copy environment template**:
   ```bash
   cp .env.example .env
   ```

2. **Edit configuration**:
   ```bash
   vim .env
   # Or use nano if you prefer:
   # nano .env
   ```

3. **Set required values**:
   ```bash
   # Domain Configuration
   DOMAIN=oc-agents.yourdomain.com
   ADMIN_EMAIL=your-email@domain.com

   # OC-Agents Configuration
   DEPLOYMENT_MODE=api
   OPENCLAW_VERSION=main
   DOCKER_HUB_USER=drewisonline

   # Generate Secure Secrets (run these commands)
   BASIC_AUTH_USER=admin
   BASIC_AUTH_PASSWORD=$(openssl rand -base64 32)
   JWT_SECRET=$(openssl rand -hex 32)
   INTERNAL_API_KEY=$(openssl rand -hex 32)

   # Database Passwords (run these commands)
   POSTGRES_PASSWORD=$(openssl rand -base64 32)
   REDIS_PASSWORD=$(openssl rand -base64 32)

   # AI Provider Keys (for API mode)
   ANTHROPIC_API_KEY=sk-ant-your-actual-key-here
   # OR
   OPENAI_API_KEY=sk-your-openai-key-here

   # Agent Configuration
   MAX_CONCURRENT_AGENTS=12
   RATE_LIMIT_PER_AGENT=30
   RATE_LIMIT_GLOBAL=360

   # Security
   SKILL_ALLOWLIST_ENABLED=true
   SKILL_MARKETPLACE_ENABLED=false
   ```

4. **Save passwords securely**:
   ```bash
   # Print passwords to save in password manager
   echo "Basic Auth Password: $(grep BASIC_AUTH_PASSWORD .env | cut -d= -f2)"
   echo "Postgres Password: $(grep POSTGRES_PASSWORD .env | cut -d= -f2)"
   echo "Redis Password: $(grep REDIS_PASSWORD .env | cut -d= -f2)"
   ```

### Step 5: Deploy OC-Agents

1. **Run deployment script**:
   ```bash
   ./scripts/deploy.sh
   ```

   This will:
   - ✅ Validate configuration
   - ✅ Pull/build Docker images
   - ✅ Start all services
   - ✅ Initialize database
   - ✅ Register agents
   - ✅ Configure HTTPS

   **Expected time**: 5-10 minutes

2. **Monitor deployment**:
   ```bash
   # Watch logs in real-time
   docker compose logs -f

   # Check service status
   docker compose ps
   ```

### Step 6: Verify Installation

```bash
./scripts/verify.sh
```

Expected output:
```
======================================================================
Verification Summary
======================================================================

Passed:   42
Warnings: 0
Failed:   0

✓ All critical checks passed!
```

### Step 7: Access OC-Agents

1. **Open browser** and navigate to:
   ```
   https://oc-agents.yourdomain.com
   ```

2. **Login** with credentials from `.env`:
   - Username: `admin` (or your BASIC_AUTH_USER)
   - Password: (your BASIC_AUTH_PASSWORD)

3. **Verify**:
   - Dashboard loads ✅
   - 12 agents listed ✅
   - No errors in console ✅

## 🔒 Post-Deployment Security

### 1. Set Up DigitalOcean Cloud Firewall

1. Go to **Networking → Firewalls**
2. **Create Firewall**
3. **Inbound Rules**:
   ```
   SSH (22)   - Your IP only (for security)
   HTTP (80)  - All IPv4/IPv6
   HTTPS (443)- All IPv4/IPv6
   ```
4. **Outbound Rules**:
   ```
   All TCP - All destinations
   All UDP - All destinations
   ```
5. **Apply to**: Select `oc-agents-prod` droplet

### 2. Enable Monitoring & Alerts

1. **Monitoring** → **Alerts** → **Create Alert Policy**
2. **Configure Alerts**:
   - CPU > 90% for 5 minutes → Email
   - Memory > 90% for 5 minutes → Email
   - Disk > 85% → Email

### 3. Set Up Automated Backups

**Option A: DigitalOcean Droplet Backups**
1. Go to droplet → **Backups**
2. Enable backups (+20% of droplet cost)
3. Weekly automatic snapshots

**Option B: Application Backups to Spaces**
1. **Create Space**:
   - Go to **Spaces** → **Create Space**
   - Name: `oc-agents-backups`
   - Region: Same as droplet

2. **Create Access Key**:
   - API → **Spaces Keys** → **Generate New Key**
   - Save Access Key and Secret Key

3. **Configure on droplet**:
   ```bash
   apt-get install -y s3cmd

   s3cmd --configure
   # Access Key: <your-key>
   # Secret Key: <your-secret>
   # Default Region: <your-region>
   # S3 Endpoint: <region>.digitaloceanspaces.com
   # DNS-style bucket: %(bucket)s.<region>.digitaloceanspaces.com
   ```

4. **Set up automated backups**:
   ```bash
   crontab -e
   # Add:
   0 2 * * * cd /opt/oc-agents-deploy && ./scripts/backup.sh --auto && s3cmd put backups/*.tar.gz s3://oc-agents-backups/
   ```

### 4. Lock Down SSH

1. **Create non-root user**:
   ```bash
   adduser deploy
   usermod -aG sudo deploy
   usermod -aG docker deploy
   ```

2. **Copy SSH keys**:
   ```bash
   rsync --archive --chown=deploy:deploy ~/.ssh /home/deploy
   ```

3. **Disable root SSH**:
   ```bash
   vim /etc/ssh/sshd_config
   # Change:
   PermitRootLogin no
   PasswordAuthentication no

   systemctl restart ssh
   ```

4. **Test new user**:
   ```bash
   # From your local machine:
   ssh deploy@YOUR_DROPLET_IP
   sudo su
   ```

## 📊 Monitoring & Maintenance

### Daily Checks
```bash
# Quick health check
./scripts/verify.sh

# Check logs for errors
docker compose logs --since 1h | grep -i error
```

### Weekly Tasks
```bash
# Review agent activity
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT name, total_executions, failed_executions, avg_execution_time_ms
FROM agents
ORDER BY total_executions DESC;
"

# Check disk usage
df -h
docker system df
```

### Monthly Tasks
```bash
# Update system
apt-get update && apt-get upgrade -y

# Update Docker images
./scripts/update.sh

# Test backup restore
./scripts/backup.sh
# (Optional) ./scripts/backup.sh --restore <backup-file>
```

## 🆘 Troubleshooting

### Can't SSH to Droplet
- Check droplet is running (DigitalOcean console)
- Try web console: Droplet → Access → Launch Console
- Check firewall rules
- Verify SSH key is correct

### Services Won't Start
```bash
# Check logs
docker compose logs

# Check disk space
df -h

# Restart services
docker compose restart
```

### Can't Access Web UI
- Verify DNS: `nslookup oc-agents.yourdomain.com`
- Check firewall: `sudo ufw status`
- Check Caddy logs: `docker compose logs caddy`
- Test locally: `curl -I http://localhost`

### High Resource Usage
```bash
# Check resource usage
docker stats

# Increase droplet size:
# DigitalOcean → Droplet → Resize (requires shutdown)
```

## 💰 Cost Estimation

### Basic Setup (API Mode)
```
Droplet (4GB):        $24/mo
Monitoring:            Free
Backups (optional):   $4.80/mo (20% of droplet)
Space (optional):     $5/mo (250GB)
Bandwidth:            Free (1TB included)
-----------------------------------
Total:                $24-34/mo
```

### With Managed Services
```
Droplet (2GB):        $12/mo (smaller, just for app)
Managed PostgreSQL:   $15/mo
Managed Redis:        $15/mo
Space:                $5/mo
-----------------------------------
Total:                $47/mo
```

### With Load Balancer (High Traffic)
```
2x Droplets (4GB):    $48/mo
Load Balancer:        $12/mo
Managed PostgreSQL:   $15/mo
Managed Redis:        $15/mo
Space:                $5/mo
-----------------------------------
Total:                $95/mo
```

## 🎓 Next Steps

1. ✅ Droplet created and configured
2. ✅ OC-Agents deployed and verified
3. ⬜ Set up automated backups
4. ⬜ Configure monitoring alerts
5. ⬜ Enable Cloud Firewall
6. ⬜ Lock down SSH access
7. ⬜ Document credentials securely
8. ⬜ Train team on usage
9. ⬜ Set up staging environment (optional)
10. ⬜ Configure CI/CD pipeline

## 📞 Support

- **DigitalOcean Docs**: https://docs.digitalocean.com/
- **DigitalOcean Community**: https://www.digitalocean.com/community
- **Deployment Issues**: See `docs/TROUBLESHOOTING.md`
- **24/7 Support**: DigitalOcean support tickets (Premium tier)

---

**Your DigitalOcean infrastructure is ready for production!** 🚀
