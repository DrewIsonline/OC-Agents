# Security Guide

This document outlines the security architecture, best practices, and operational procedures for OpenClaw deployment.

## 🔒 Security Architecture

### Defense in Depth

OpenClaw implements multiple layers of security:

```
┌─────────────────────────────────────────┐
│  Internet                               │
└───────────────┬─────────────────────────┘
                │
        ┌───────▼────────┐
        │  UFW Firewall  │ Layer 1: Network
        │  fail2ban      │
        └───────┬────────┘
                │
        ┌───────▼────────┐
        │  Caddy Proxy   │ Layer 2: TLS + Auth
        │  HTTPS + Basic │
        └───────┬────────┘
                │
        ┌───────▼────────┐
        │  OpenClaw      │ Layer 3: Application
        │  + Auth/AuthZ  │
        └───────┬────────┘
                │
        ┌───────▼────────┐
        │  Skill         │ Layer 4: Capability Control
        │  Allowlist     │
        └───────┬────────┘
                │
        ┌───────▼────────┐
        │  Agent         │ Layer 5: Execution
        │  Sandboxes     │
        └───────┬────────┘
                │
        ┌───────▼────────┐
        │  Audit Logs    │ Layer 6: Monitoring
        │  & Alerts      │
        └────────────────┘
```

## 🛡️ Threat Model

### In Scope

This deployment protects against:

1. **Unauthorized Access**
   - Brute force attacks (fail2ban)
   - Unauthenticated access (basic auth + JWT)
   - Network scanning (firewall)

2. **Malicious Code Execution**
   - Unapproved skills (allowlist)
   - File system access outside workspace
   - Unrestricted network access
   - Command injection

3. **Data Breaches**
   - Database access (isolated network)
   - API key exposure (environment variables only)
   - Log data leakage (access control)

4. **Supply Chain Attacks**
   - Community marketplace disabled
   - Manual skill review required
   - Pinned OpenClaw version

### Out of Scope

This deployment does NOT protect against:

1. **Physical Access**: Assumes server is physically secure
2. **Root Compromise**: If attacker gains root, all bets are off
3. **Side-channel Attacks**: Timing attacks, cache attacks, etc.
4. **Zero-day Vulnerabilities**: In Docker, Linux kernel, dependencies
5. **Social Engineering**: Tricking admins into approving malicious skills

## 🔐 Security Features

### 1. Skill Allowlist

**How it works**:
- All skills stored in PostgreSQL `skills` table
- Three statuses: `pending`, `approved`, `rejected`
- Agents can only use `approved` skills
- Manual review required for new skills

**Managing skills**:

```bash
# List all skills
docker compose exec openclaw python3 /app/src/skill_allowlist.py list

# List pending reviews
docker compose exec openclaw python3 /app/src/skill_allowlist.py list --status pending

# Inspect a skill
docker compose exec openclaw python3 /app/src/skill_allowlist.py show skill_name

# Approve after review
docker compose exec openclaw python3 /app/src/skill_allowlist.py approve skill_name --reviewer "your-name"

# Reject
docker compose exec openclaw python3 /app/src/skill_allowlist.py reject skill_name --reviewer "your-name"
```

**Review workflow**:

1. **Identify**: New skill appears with `pending` status
2. **Extract**: Get skill code for review
3. **Analyze**: Check for:
   - File system access patterns
   - Network requests
   - Command execution
   - Data exfiltration risks
   - Obfuscation or suspicious patterns
4. **Test**: Run in isolated environment if possible
5. **Decide**: Approve or reject with documented reason
6. **Monitor**: Watch audit logs after approval

**Red flags in skill code**:

```python
# Dangerous patterns to watch for:

# 1. Unrestricted file access
open("/etc/passwd", "r")  # ❌ Access outside workspace
os.system("cat /etc/passwd")  # ❌ Shell injection

# 2. Network access to arbitrary domains
requests.get(user_input_url)  # ❌ No domain validation

# 3. Command execution
subprocess.run(["rm", "-rf", "/"])  # ❌ Destructive commands
eval(user_input)  # ❌ Code execution

# 4. Data exfiltration
send_to_external_server(sensitive_data)  # ❌ Unvalidated endpoints

# 5. Obfuscation
exec(base64.b64decode("..."))  # ❌ Hidden functionality
```

**Safe patterns**:

```python
# Safe skill example:

# 1. Restricted file access
workspace = os.getenv("AGENT_WORKSPACE", "/workspace")
file_path = os.path.join(workspace, safe_filename)
if not os.path.abspath(file_path).startswith(workspace):
    raise SecurityError("Path traversal attempt")

# 2. Domain allowlist
ALLOWED_DOMAINS = os.getenv("ALLOWED_DOMAINS", "").split(",")
if urlparse(url).netloc not in ALLOWED_DOMAINS:
    raise SecurityError("Domain not allowed")

# 3. No command execution
# Use libraries instead of subprocess

# 4. Input validation
assert re.match(r'^[a-zA-Z0-9_-]+$', user_input)
```

### 2. Audit Logging

**What is logged**:
- All tool executions (arguments, results, timing)
- File access (read, write, delete)
- Network requests (URL, method, status)
- Authentication events
- Errors and failures

**Log locations**:
- **Database**: PostgreSQL `audit_logs` table (structured, queryable)
- **Files**: `/var/log/openclaw/audit.log` (JSON lines, for SIEM)

**Querying audit logs**:

```sql
-- Recent agent activity
SELECT
    timestamp, agent_name, action, resource_id, status
FROM audit_logs
WHERE agent_id = 'agent-uuid'
ORDER BY timestamp DESC
LIMIT 100;

-- Failed operations
SELECT
    timestamp, agent_name, action, error_message
FROM audit_logs
WHERE status = 'failure'
ORDER BY timestamp DESC;

-- File access by agent
SELECT
    timestamp, resource_id, details->>'operation'
FROM audit_logs
WHERE agent_id = 'agent-uuid'
  AND action LIKE 'file.%'
ORDER BY timestamp DESC;

-- Network requests to specific domain
SELECT
    timestamp, agent_name, details->>'url', details->>'status_code'
FROM audit_logs
WHERE action = 'network.request'
  AND details->>'url' LIKE '%example.com%';
```

**Monitoring for suspicious activity**:

```bash
# Real-time monitoring
docker compose exec openclaw tail -f /var/log/openclaw/audit.log | jq 'select(.status=="failure")'

# Daily summary of failures
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT
    date_trunc('day', timestamp) as day,
    action,
    COUNT(*) as failures
FROM audit_logs
WHERE status = 'failure'
  AND timestamp > NOW() - INTERVAL '7 days'
GROUP BY day, action
ORDER BY day DESC, failures DESC;
"
```

**Alerting** (integrate with your monitoring):

- High failure rate for an agent
- File access outside workspace
- Network requests to non-allowlisted domains
- Repeated authentication failures
- Unusual execution patterns

### 3. Network Security

**Firewall rules** (UFW):

```bash
# Applied by setup_host.sh
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp   # SSH
ufw allow 80/tcp   # HTTP (redirects to HTTPS)
ufw allow 443/tcp  # HTTPS
ufw enable
```

**Container network isolation**:

```yaml
# docker-compose.yml defines two networks:

openclaw-public:
  # Caddy only
  # Exposed to internet

openclaw-internal:
  # All services
  # NOT exposed to internet (set internal: true for stricter isolation)
```

**Domain allowlist for agents**:

```bash
# In .env
ALLOWED_DOMAINS=github.com,api.anthropic.com,*.wikipedia.org

# Enforced by skill permissions
# Agents can only make HTTP requests to allowlisted domains
```

### 4. Secrets Management

**Environment variables** (.env):

```bash
# ✓ Good: Secrets in .env (not committed)
POSTGRES_PASSWORD=$(openssl rand -base64 32)

# ✗ Bad: Hardcoded in compose file
environment:
  - POSTGRES_PASSWORD=mysecretpassword
```

**Generating secure secrets**:

```bash
# Random base64 (passwords)
openssl rand -base64 32

# Random hex (API keys, tokens)
openssl rand -hex 32

# UUID (IDs)
uuidgen
```

**Secret rotation**:

1. Generate new secret
2. Update `.env`
3. Restart affected services:
   ```bash
   docker compose up -d --force-recreate postgres
   ```
4. Update clients/services using the secret
5. Verify functionality
6. Document rotation in change log

**Never commit secrets**:

```bash
# Check before commit
git diff .env

# If accidentally committed:
git filter-branch --force --index-filter \
  "git rm --cached --ignore-unmatch .env" \
  --prune-empty --tag-name-filter cat -- --all

# Then rotate all secrets!
```

### 5. Container Security

**Non-root users**:

```dockerfile
# All containers run as non-root
USER 1000:1000

# Or named user
RUN useradd -m -u 1000 openclaw
USER openclaw
```

**Read-only filesystems** (where possible):

```yaml
services:
  openclaw:
    read_only: true
    tmpfs:
      - /tmp
      - /var/log
```

**Resource limits**:

```yaml
deploy:
  resources:
    limits:
      cpus: '2'
      memory: 4g
```

**Least-privilege volumes**:

```yaml
volumes:
  # Read-only configs
  - ./agents:/app/agents:ro
  - ./src:/app/src:ro

  # Writable data
  - agent_workspaces:/workspace
  - audit_logs:/var/log/openclaw
```

**Security scanning**:

```bash
# Scan images for vulnerabilities
docker scan openclaw-gateway

# Update base images regularly
docker compose pull
docker compose up -d --build
```

### 6. Database Security

**Connection security**:
- PostgreSQL only accessible via internal network
- Authentication required (SCRAM-SHA-256)
- Encrypted connections (TLS) in production

**Access control**:

```sql
-- Principle of least privilege
GRANT SELECT, INSERT, UPDATE ON agents TO openclaw;
GRANT SELECT ON skills TO openclaw;
-- No DELETE or ALTER permissions unless needed
```

**Sensitive data**:

```sql
-- Encrypt sensitive columns (if needed)
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- Store encrypted
INSERT INTO agents (name, config)
VALUES ('agent', pgp_sym_encrypt('sensitive', 'encryption-key'));

-- Retrieve encrypted
SELECT pgp_sym_decrypt(config::bytea, 'encryption-key') FROM agents;
```

**SQL injection prevention**:
- Use parameterized queries always
- Never interpolate user input into SQL

```python
# ✓ Good: Parameterized
cursor.execute("SELECT * FROM agents WHERE name = %s", (agent_name,))

# ✗ Bad: String interpolation (SQL injection!)
cursor.execute(f"SELECT * FROM agents WHERE name = '{agent_name}'")
```

## 🚨 Incident Response

### Detection

**Monitor for**:
1. Unusual spike in failed authentications
2. Agents accessing files outside workspace
3. Network requests to unusual domains
4. High error rates
5. Unexpected resource usage
6. New skills pending approval from unknown sources

### Response Procedures

**1. Suspicious Agent Activity**:

```bash
# Stop the agent
docker compose exec postgres psql -U openclaw -d openclaw -c "
UPDATE agents SET status = 'suspended' WHERE name = 'suspicious-agent';
"

# Review audit logs
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT * FROM audit_logs
WHERE agent_name = 'suspicious-agent'
ORDER BY timestamp DESC
LIMIT 100;
"

# Quarantine workspace
docker run --rm -v openclaw-agent-workspaces:/data alpine \
  tar czf /data/quarantine/suspicious-agent-$(date +%s).tar.gz \
  /data/suspicious-agent/
```

**2. Compromised API Key**:

```bash
# Rotate immediately
vim .env  # Update ANTHROPIC_API_KEY or OPENAI_API_KEY

# Restart services
docker compose restart openclaw

# Revoke old key at provider (Anthropic/OpenAI dashboard)

# Check for abuse in audit logs
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT
    COUNT(*),
    SUM(execution_time_ms)
FROM audit_logs
WHERE timestamp > NOW() - INTERVAL '24 hours';
"
```

**3. Malicious Skill Detected**:

```bash
# Immediately reject and disable
docker compose exec openclaw python3 /app/src/skill_allowlist.py \
  reject malicious-skill --reviewer "security-team"

# Find agents using this skill
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT a.name
FROM agents a
JOIN agent_skills aks ON a.id = aks.agent_id
JOIN skills s ON aks.skill_id = s.id
WHERE s.name = 'malicious-skill';
"

# Suspend those agents
docker compose exec postgres psql -U openclaw -d openclaw -c "
UPDATE agents SET status = 'suspended'
WHERE id IN (
  SELECT a.id FROM agents a
  JOIN agent_skills aks ON a.id = aks.agent_id
  JOIN skills s ON aks.skill_id = s.id
  WHERE s.name = 'malicious-skill'
);
"

# Review damage in audit logs
docker compose exec postgres psql -U openclaw -d openclaw -c "
SELECT * FROM audit_logs
WHERE details->>'tool_name' = 'malicious-skill'
ORDER BY timestamp;
"
```

**4. System Breach**:

```bash
# Immediate actions:
1. Shut down services
   docker compose down

2. Preserve evidence
   ./scripts/backup.sh --auto
   cp -r /var/log /root/incident-$(date +%s)/

3. Isolate system
   ufw deny from any to any

4. Notify stakeholders

5. Begin forensics (offline)

6. Rotate ALL secrets

7. Restore from clean backup

8. Apply patches/fixes

9. Restore service gradually

10. Post-mortem analysis
```

## 🔍 Security Checklist

### Pre-deployment

- [ ] Changed all default passwords
- [ ] Generated secure secrets (32+ bytes)
- [ ] Configured `.env` with production values
- [ ] Reviewed agent configurations
- [ ] Reviewed skill allowlist
- [ ] Enabled SKILL_ALLOWLIST_ENABLED=true
- [ ] Set SKILL_MARKETPLACE_ENABLED=false
- [ ] Configured ALLOWED_DOMAINS
- [ ] Set up firewall (UFW)
- [ ] Enabled fail2ban
- [ ] Configured automatic security updates
- [ ] Set up TLS/HTTPS with valid certificate
- [ ] Enabled audit logging
- [ ] Configured backup schedule

### Post-deployment

- [ ] Ran verify.sh successfully
- [ ] Tested authentication
- [ ] Reviewed audit logs
- [ ] Tested backup and restore
- [ ] Verified firewall rules
- [ ] Checked container resource usage
- [ ] Set up monitoring/alerting
- [ ] Documented secrets location
- [ ] Trained team on skill review process
- [ ] Established incident response plan

### Ongoing

- [ ] Review audit logs weekly
- [ ] Review pending skills within 24h
- [ ] Test backups monthly
- [ ] Rotate secrets quarterly
- [ ] Update Docker images monthly
- [ ] Review agent activity monthly
- [ ] Scan for CVEs monthly
- [ ] Review firewall rules quarterly
- [ ] Conduct security assessment annually

## 📞 Reporting Security Issues

If you discover a security vulnerability:

1. **Do not** open a public GitHub issue
2. Email: security@yourcompany.com
3. Include:
   - Description of vulnerability
   - Steps to reproduce
   - Potential impact
   - Suggested fix (if any)
4. Allow 90 days for patching before disclosure

## 📚 Additional Resources

- [OWASP Top 10](https://owasp.org/www-project-top-ten/)
- [Docker Security Best Practices](https://docs.docker.com/develop/security-best-practices/)
- [CIS Docker Benchmark](https://www.cisecurity.org/benchmark/docker)
- [NIST Cybersecurity Framework](https://www.nist.gov/cyberframework)

---

**Security is a process, not a product. Stay vigilant.**
