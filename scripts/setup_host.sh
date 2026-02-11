#!/bin/bash
# =============================================================================
# OpenClaw Host Setup Script
# =============================================================================
# Prepares Ubuntu 22.04 DigitalOcean droplet for OpenClaw deployment
# Run as root or with sudo

set -e

echo "======================================================================"
echo "OpenClaw Host Setup"
echo "======================================================================"

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo "Please run as root or with sudo"
    exit 1
fi

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Parse arguments
ENABLE_GPU=false
while [[ $# -gt 0 ]]; do
    case $1 in
        --gpu)
            ENABLE_GPU=true
            shift
            ;;
        *)
            echo "Unknown option: $1"
            echo "Usage: $0 [--gpu]"
            exit 1
            ;;
    esac
done

echo -e "${GREEN}[1/8] Updating system packages...${NC}"
apt-get update
apt-get upgrade -y

echo -e "${GREEN}[2/8] Installing dependencies...${NC}"
apt-get install -y \
    apt-transport-https \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    software-properties-common \
    git \
    vim \
    htop \
    ufw \
    fail2ban \
    unattended-upgrades

echo -e "${GREEN}[3/8] Installing Docker...${NC}"
# Remove old Docker versions
apt-get remove -y docker docker-engine docker.io containerd runc || true

# Add Docker GPG key
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg

# Add Docker repository
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu \
  $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

# Install Docker
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Start and enable Docker
systemctl start docker
systemctl enable docker

# Add current user to docker group (if not root)
if [ -n "$SUDO_USER" ]; then
    usermod -aG docker $SUDO_USER
    echo -e "${YELLOW}Note: Log out and back in for docker group membership to take effect${NC}"
fi

echo -e "${GREEN}[4/8] Verifying Docker installation...${NC}"
docker --version
docker compose version

if [ "$ENABLE_GPU" = true ]; then
    echo -e "${GREEN}[5/8] Installing NVIDIA Container Toolkit...${NC}"

    # Install NVIDIA drivers if not already installed
    if ! command -v nvidia-smi &> /dev/null; then
        echo "Installing NVIDIA drivers..."
        apt-get install -y nvidia-driver-525 nvidia-utils-525
        echo -e "${YELLOW}Note: System reboot required for NVIDIA drivers to load${NC}"
    fi

    # Install NVIDIA Container Toolkit
    distribution=$(. /etc/os-release;echo $ID$VERSION_ID)
    curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
    curl -s -L https://nvidia.github.io/libnvidia-container/$distribution/libnvidia-container.list | \
        sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
        tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

    apt-get update
    apt-get install -y nvidia-container-toolkit

    # Configure Docker to use NVIDIA runtime
    nvidia-ctk runtime configure --runtime=docker
    systemctl restart docker

    echo -e "${GREEN}GPU support enabled!${NC}"
else
    echo -e "${YELLOW}[5/8] Skipping GPU setup (use --gpu flag to enable)${NC}"
fi

echo -e "${GREEN}[6/8] Configuring firewall (UFW)...${NC}"
# Disable UFW temporarily
ufw --force disable

# Set default policies
ufw default deny incoming
ufw default allow outgoing

# Allow SSH (change port if you use non-standard)
ufw allow 22/tcp comment 'SSH'

# Allow HTTP and HTTPS
ufw allow 80/tcp comment 'HTTP'
ufw allow 443/tcp comment 'HTTPS'

# Enable UFW
ufw --force enable

echo -e "${GREEN}[7/8] Configuring fail2ban...${NC}"
# Create jail.local for fail2ban
cat > /etc/fail2ban/jail.local <<EOF
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 5

[sshd]
enabled = true
port = 22
logpath = %(sshd_log)s
backend = %(sshd_backend)s

[nginx-http-auth]
enabled = true
filter = nginx-http-auth
port = http,https
logpath = /var/log/nginx/error.log

[nginx-limit-req]
enabled = true
filter = nginx-limit-req
port = http,https
logpath = /var/log/nginx/error.log
EOF

systemctl enable fail2ban
systemctl restart fail2ban

echo -e "${GREEN}[8/8] Configuring automatic security updates...${NC}"
cat > /etc/apt/apt.conf.d/50unattended-upgrades <<EOF
Unattended-Upgrade::Allowed-Origins {
    "\${distro_id}:\${distro_codename}";
    "\${distro_id}:\${distro_codename}-security";
    "\${distro_id}ESMApps:\${distro_codename}-apps-security";
    "\${distro_id}ESM:\${distro_codename}-infra-security";
};
Unattended-Upgrade::AutoFixInterruptedDpkg "true";
Unattended-Upgrade::MinimalSteps "true";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
EOF

# Enable automatic updates
cat > /etc/apt/apt.conf.d/20auto-upgrades <<EOF
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::AutocleanInterval "7";
APT::Periodic::Unattended-Upgrade "1";
EOF

echo ""
echo "======================================================================"
echo -e "${GREEN}Host setup complete!${NC}"
echo "======================================================================"
echo ""
echo "Next steps:"
echo "  1. Clone the openclaw-deploy repository"
echo "  2. Copy .env.example to .env and configure"
echo "  3. Run ./scripts/deploy.sh to start OpenClaw"
echo ""

if [ "$ENABLE_GPU" = true ]; then
    echo -e "${YELLOW}Note: If NVIDIA drivers were just installed, reboot the system first:${NC}"
    echo "  sudo reboot"
    echo ""
fi

echo "Security notes:"
echo "  - UFW firewall is enabled (ports 22, 80, 443 open)"
echo "  - fail2ban is configured for SSH and nginx"
echo "  - Automatic security updates are enabled"
echo ""
