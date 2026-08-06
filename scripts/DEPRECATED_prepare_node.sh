#!/bin/bash

# Define terminal colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Resolve the repository root directory and navigate to it
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." &> /dev/null && pwd)"
cd "$ROOT_DIR" || exit

print_step() {
    echo -e "\n${BLUE}==>${NC} ${GREEN}${1}${NC}"
}
print_warning() {
    echo -e "${YELLOW}WARNING:${NC} ${1}"
}

if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Error: Please run this script as root (e.g., sudo ./scripts/prepare_node.sh)${NC}"
    exit 1
fi

print_step "Step 1/9: Updating system and installing base dependencies..."
apt-get update && apt-get upgrade -y
apt-get install -y curl wget git jq htop software-properties-common apt-transport-https ca-certificates

print_step "Step 2/9: Installing networking, storage tools and time synchronization..."
apt-get install -y wireguard-tools open-iscsi nfs-common util-linux chrony
systemctl enable chrony
systemctl start chrony

print_step "Step 3/9: Disabling Swap (Kubernetes requirement)..."
swapoff -a
sed -i '/ swap / s/^\(.*\)$/#\1/g' /etc/fstab
echo "Swap disabled."

print_step "Step 4/9: Configuring sysctl for OpenSearch..."
if grep -q "vm.max_map_count" /etc/sysctl.conf; then
    sed -i 's/^.*vm.max_map_count.*/vm.max_map_count=262144/' /etc/sysctl.conf
else
    echo "vm.max_map_count=262144" >> /etc/sysctl.conf
fi
sysctl -p

print_step "Step 5/9: Configuring UFW Firewall for K3s..."
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow 6443/tcp
ufw allow 8472/udp
ufw allow 10250/tcp
ufw allow 51820/udp
ufw --force enable
echo "Firewall rules applied."

print_step "Step 6/9: Configuring CLI aliases (k = kubectl)..."
cat <<EOF > /etc/profile.d/k8s_aliases.sh
alias k='kubectl'
EOF
source /etc/profile.d/k8s_aliases.sh
echo "Alias 'k' configured for kubectl."

print_step "Step 7/9: Generating environment template..."
if [ ! -f ".env" ] && [ -f ".env.template" ]; then
    cp .env.template .env
    chmod 600 .env
    echo -e "${GREEN}Copied .env.template to .env with restrictive permissions (600).${NC}"
else
    echo "Skipping .env generation (.env already exists or .env.template is missing)."
fi

print_step "Step 8/9: Checking K3s and Kubectl status..."
CLUSTER_READY=false

if command -v k3s &> /dev/null; then
    echo -e "${GREEN}✔ K3s executable found.${NC}"
    if command -v kubectl &> /dev/null && kubectl get nodes &> /dev/null; then
        echo -e "${GREEN}✔ Kubectl is working and communicating with the cluster.${NC}"
        kubectl get nodes
        CLUSTER_READY=true
    else
        print_warning "Kubectl cannot connect to the cluster. (If this is an agent node, this is normal)."
    fi
else
    echo -e "${RED}❌ K3s IS NOT INSTALLED!${NC}"
    echo -e "To install the K3s server (master node), run this command after this script finishes:"
    echo -e "${YELLOW}curl -sfL https://get.k3s.io | sh -${NC}"
fi

print_step "Step 9/9: Installing CloudNativePG Operator..."
if [ "$CLUSTER_READY" = true ]; then
    echo "Cluster is ready. Installing CloudNativePG CRDs..."
    kubectl apply --server-side -f https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-1.22/releases/cnpg-1.22.1.yaml
    echo -e "${GREEN}CloudNativePG operator installed!${NC}"
else
    print_warning "Skipping CloudNativePG installation because K3s/Kubectl is not ready."
    echo -e "Once you have installed K3s, you MUST run this manually to support Postgres databases:"
    echo -e "${YELLOW}kubectl apply --server-side -f https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-1.22/releases/cnpg-1.22.1.yaml${NC}"
fi

echo -e "\n${BLUE}======================================================${NC}"
echo -e "${GREEN}Node preparation completed successfully!${NC}"
echo -e "${BLUE}======================================================${NC}\n"
