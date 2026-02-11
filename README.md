# OpenClaw Production Deployment

Production-grade deployment for self-hosting **OpenClaw** (formerly Moltbot/Clawdbot) on Ubuntu 22.04 using Docker Compose. This repository provides everything needed to run a secure, scalable AI agent orchestration platform with support for up to 12 concurrent company agents.

## 🚀 Features

- **Two Deployment Modes**:
  - **API Mode**: Use Claude/OpenAI APIs (no GPU required)
  - **Local Model Mode**: Run local LLMs with NVIDIA GPU acceleration

- **Production-Ready**:
  - HTTPS with automatic TLS (Let's Encrypt or self-signed)
  - Reverse proxy with Caddy
  - PostgreSQL for durable state
  - Redis for queuing and caching
  - Comprehensive logging and audit trails

- **Security Hardened**:
  - Skill allowlist with manual review workflow
  - Disabled community marketplace
  - Non-root containers
  - Basic authentication
  - UFW firewall configuration
  - fail2ban integration

- **12 Pre-configured Agents**:
  - Research, Analyst, Writer, SEO Auditor
  - Sales Ops, Support Triage, Dev Assistant, QA
  - Compliance, Project Manager, Data Extractor, Automation Builder

- **Operational Excellence**:
  - Automated backups
  - Health checks and monitoring
  - Easy updates with rollback support
  - Verification scripts

## 📋 Prerequisites

- Ubuntu 22.04 LTS (DigitalOcean droplet or similar)
- Minimum 4GB RAM, 2 CPU cores, 40GB storage
- Domain name with DNS configured (for production HTTPS)
- For local model mode: NVIDIA GPU with 8GB+ VRAM

## 🛠️ Quick Start

### 1. Prepare Your Host

SSH into your Ubuntu 22.04 server and run the setup script:

```bash
# Clone this repository
git clone https://github.com/yourusername/openclaw-deploy.git
cd openclaw-deploy

# Run host setup (installs Docker, configures firewall, etc.)
sudo ./scripts/setup_host.sh

# For GPU support, add --gpu flag
sudo ./scripts/setup_host.sh --gpu
```

The setup script will:
- Install Docker and Docker Compose
- Configure UFW firewall (ports 22, 80, 443)
- Set up fail2ban
- Enable automatic security updates
- (Optional) Install NVIDIA container toolkit for GPU support

### 2. Configure Environment

Copy the example environment file and edit it:

```bash
cp .env.example .env
vim .env
```

**Required configurations**:

```bash
# Your domain (e.g., openclaw.yourcompany.com)
DOMAIN=your-domain.com

# Admin email for Let's Encrypt
ADMIN_EMAIL=admin@yourcompany.com

# Deployment mode: 'api' or 'local'
DEPLOYMENT_MODE=api

# Security credentials (CHANGE THESE!)
BASIC_AUTH_USER=admin
BASIC_AUTH_PASSWORD=$(openssl rand -base64 32)
JWT_SECRET=$(openssl rand -hex 32)
INTERNAL_API_KEY=$(openssl rand -hex 32)

# Database passwords (CHANGE THESE!)
POSTGRES_PASSWORD=$(openssl rand -base64 32)
REDIS_PASSWORD=$(openssl rand -base64 32)

# AI Provider API Keys (for API mode)
ANTHROPIC_API_KEY=sk-ant-your-key-here
# OR
OPENAI_API_KEY=sk-your-openai-key-here
```

See [.env.example](.env.example) for all available options.

### 3. Configure DNS

Point your domain to your server's IP address:

```
A Record: openclaw.yourcompany.com → YOUR_SERVER_IP
```

Wait for DNS propagation (can take up to 24 hours, but usually minutes).

### 4. Deploy OpenClaw

```bash
./scripts/deploy.sh
```

This will:
1. Validate configuration
2. Pull/build Docker images
3. Start all services
4. Initialize database and agents
5. Configure HTTPS (via Let's Encrypt or self-signed)

**Deployment takes 5-10 minutes** on first run.

### 5. Verify Installation

```bash
./scripts/verify.sh
```

This runs comprehensive checks:
- Container health
- Network connectivity
- Database setup
- Agent registration
- Security configuration
- GPU availability (local mode)

### 6. Access OpenClaw

Navigate to `https://your-domain.com` and log in with your `BASIC_AUTH_USER` and `BASIC_AUTH_PASSWORD`.

## 🔧 Deployment Modes

### API Mode (Recommended for Getting Started)

Uses external AI providers (Claude/OpenAI). No GPU required.

**Pros**:
- No GPU needed
- Lower resource requirements
- Latest models
- Faster cold start

**Cons**:
- Requires API keys
- Ongoing API costs
- Data sent to third parties

**Configuration**:
```bash
DEPLOYMENT_MODE=api
ANTHROPIC_API_KEY=sk-ant-your-key
DEFAULT_MODEL=claude-sonnet-4-5
```

### Local Model Mode (Advanced)

Runs open-source LLMs locally using your GPU.

**Pros**:
- Complete data privacy
- No per-request costs
- No API rate limits

**Cons**:
- Requires NVIDIA GPU (8GB+ VRAM)
- Higher resource requirements
- Model quality varies

**Configuration**:
```bash
DEPLOYMENT_MODE=local
LOCAL_MODEL_NAME=TheBloke/Mistral-7B-Instruct-v0.2-GGUF
LOCAL_MODEL_FILE=mistral-7b-instruct-v0.2.Q5_K_M.gguf
GPU_LAYERS=35
```

**Deploy local mode**:
```bash
docker compose -f docker-compose.yml -f docker-compose.local-model.yml up -d
```

## 🤖 Company Agents

This deployment includes 12 pre-configured agents:

| Agent | Purpose | Skills |
|-------|---------|--------|
| **Research** | Web research, fact-checking | search_web, http_request, read/write files |
| **Analyst** | Data analysis, metrics | read/write files, http_request |
| **Writer** | Content creation, copywriting | read/write files, search_web |
| **SEO Auditor** | SEO analysis and optimization | http_request, search_web, read/write files |
| **Sales Ops** | Lead qualification, CRM | read/write files, http_request |
| **Support Triage** | Ticket categorization, responses | read/write files, search_web |
| **Dev Assistant** | Code review, documentation | read/write files, search_web |
| **QA** | Test planning, validation | read/write files |
| **Compliance** | Regulatory compliance review | read/write files, search_web |
| **Project Manager** | Project planning, tracking | read/write files |
| **Data Extractor** | Data parsing, transformation | read/write files, http_request |
| **Automation Builder** | Workflow automation design | read/write files, search_web |

Agent configurations are in [`agents/`](agents/) directory. Customize as needed.

## 🔐 Security

See [SECURITY.md](SECURITY.md) for comprehensive security documentation.

**Key Security Features**:

1. **Skill Allowlist**: All skills must be manually approved
2. **Marketplace Disabled**: No automatic installation of community skills
3. **Audit Logging**: All agent actions logged to database and files
4. **Network Restrictions**: Agents can only access allowlisted domains
5. **File Access Limits**: Agents restricted to `/workspace` directory
6. **Non-root Containers**: All containers run as unprivileged users
7. **HTTPS Only**: TLS encryption for all web traffic
8. **Basic Auth**: Password protection on web interface

**Managing the Skill Allowlist**:

```bash
# List all skills
docker compose exec openclaw python3 /app/src/skill_allowlist.py list

# List pending skills
docker compose exec openclaw python3 /app/src/skill_allowlist.py list --status pending

# Approve a skill
docker compose exec openclaw python3 /app/src/skill_allowlist.py approve skill_name --reviewer "your-name"

# Reject a skill
docker compose exec openclaw python3 /app/src/skill_allowlist.py reject skill_name --reviewer "your-name"
```

## 📊 Operations

### View Logs

```bash
# All services
docker compose logs -f

# Specific service
docker compose logs -f openclaw

# Agent factory
docker compose logs -f agent-factory

# Audit logs
docker compose exec openclaw tail -f /var/log/openclaw/audit.log
```

### Manage Services

```bash
# Check status
docker compose ps

# Restart a service
docker compose restart openclaw

# Stop all services
docker compose down

# Start all services
docker compose up -d
```

### Backup

```bash
# Create backup
./scripts/backup.sh

# Automated backup (no prompts)
./scripts/backup.sh --auto

# Restore from backup
./scripts/backup.sh --restore backups/openclaw_backup_TIMESTAMP.tar.gz
```

Backups include:
- PostgreSQL database
- OpenClaw data volume
- Agent workspaces
- Audit logs
- Configuration files

**Automated Backups**: Set up a cron job:

```bash
# Add to crontab
0 2 * * * cd /path/to/openclaw-deploy && ./scripts/backup.sh --auto
```

### Update OpenClaw

```bash
# Update to latest version
./scripts/update.sh

# Update to specific version
./scripts/update.sh --version v1.3.0

# Skip pre-update backup (not recommended)
./scripts/update.sh --skip-backup
```

Updates are automatically backed up. Rollback instructions provided if update fails.

### Monitor Resources

```bash
# Container resource usage
docker stats

# Disk usage
docker system df

# Volume sizes
docker volume ls --format "{{.Name}}" | xargs -I {} docker volume inspect {} --format '{{.Name}}: {{.Mountpoint}}'
```

## 🐛 Troubleshooting

### Services won't start

```bash
# Check container logs
docker compose logs

# Check individual service
docker compose logs openclaw

# Restart services
docker compose restart
```

### Database connection errors

```bash
# Verify PostgreSQL is running
docker compose ps postgres

# Check logs
docker compose logs postgres

# Test connection
docker compose exec postgres pg_isready -U openclaw
```

### GPU not detected (local mode)

```bash
# Verify nvidia-smi works
nvidia-smi

# Check inside container
docker compose exec inference nvidia-smi

# Verify nvidia-container-toolkit is installed
dpkg -l | grep nvidia-container-toolkit
```

### HTTPS/Certificate issues

```bash
# Check Caddy logs
docker compose logs caddy

# Verify domain resolves to your IP
nslookup your-domain.com

# Test HTTP (should redirect to HTTPS)
curl -I http://your-domain.com

# Force certificate renewal
docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile
```

### Agent execution fails

```bash
# Check agent logs
docker compose logs agent-factory

# Verify agents are registered
docker compose exec postgres psql -U openclaw -d openclaw -c "SELECT name, status FROM agents;"

# Check skill allowlist
docker compose exec openclaw python3 /app/src/skill_allowlist.py list --status approved

# View audit logs for errors
docker compose exec postgres psql -U openclaw -d openclaw -c "SELECT * FROM audit_logs WHERE status='failure' ORDER BY timestamp DESC LIMIT 10;"
```

## 📁 Repository Structure

```
openclaw-deploy/
├── .env.example              # Environment configuration template
├── docker-compose.yml        # Main compose file (API mode)
├── docker-compose.local-model.yml  # Local model override
├── Caddyfile                 # Reverse proxy configuration
├── dockerfiles/
│   ├── Dockerfile.openclaw   # OpenClaw container
│   ├── Dockerfile.inference  # Local LLM inference server
│   └── *.sh                  # Entrypoint scripts
├── scripts/
│   ├── setup_host.sh         # Initial host setup
│   ├── deploy.sh             # Deployment script
│   ├── update.sh             # Update script
│   ├── backup.sh             # Backup/restore
│   └── verify.sh             # Verification checks
├── agents/                   # Agent configurations (12 YAML files)
├── src/
│   ├── agent_factory.py      # Agent orchestration
│   ├── skill_allowlist.py    # Skill management CLI
│   └── audit_logger.py       # Audit logging
├── config/
│   ├── postgres/init.sql     # Database schema
│   └── redis/redis.conf      # Redis configuration
├── README.md                 # This file
└── SECURITY.md               # Security documentation
```

## 🤝 Contributing

Contributions welcome! Please:

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Submit a pull request

## 📄 License

This deployment configuration is provided as-is. OpenClaw is licensed under its own terms.

## 🆘 Support

- **Issues**: [GitHub Issues](https://github.com/yourusername/openclaw-deploy/issues)
- **Documentation**: [docs/](docs/)
- **OpenClaw Project**: [github.com/openclaw/openclaw](https://github.com/openclaw/openclaw)

## ⚠️ Important Notes

1. **Change Default Passwords**: The `.env.example` contains placeholder passwords. Generate secure passwords before deploying.

2. **Skill Review**: Always review custom skills before approval. Malicious skills can compromise your system.

3. **API Keys**: Keep API keys secure. Use environment variables, never commit to version control.

4. **Backups**: Regular backups are critical. Test restore procedures periodically.

5. **Updates**: Monitor the OpenClaw project for security updates.

6. **Resource Limits**: Adjust container resource limits based on your workload.

7. **Firewall**: The setup script configures UFW. Adjust rules for your environment.

8. **Domain**: Using `localhost` works for testing but HTTPS will use self-signed certificates.

---

**Built with ❤️ for secure, production-grade AI agent orchestration**
