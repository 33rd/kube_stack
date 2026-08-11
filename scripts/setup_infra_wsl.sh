#!/bin/bash
# Installs Terraform, Ansible, kubectl, and dependencies on the local management machine.

if [ "$EUID" -ne 0 ]; then
    echo "Please run this script as root (e.g., sudo ./scripts/setup_infra_wsl.sh)"
    exit 1
fi

echo "Updating package lists..."
apt-get update

echo "Installing genisoimage (fixes Terraform libvirt cloud-init error) and base dependencies..."
apt-get install -y genisoimage software-properties-common curl wget gnupg apt-transport-https ca-certificates

echo "Installing Terraform..."
wget -O- https://apt.releases.hashicorp.com/gpg | gpg --dearmor | tee /usr/share/keyrings/hashicorp-archive-keyring.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | tee /etc/apt/sources.list.d/hashicorp.list
apt-get update && apt-get install -y terraform

echo "Installing Ansible..."
add-apt-repository --yes --update ppa:ansible/ansible
apt-get install -y ansible

echo "Installing Kubectl..."
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.30/deb/Release.key | gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.30/deb/ /' | tee /etc/apt/sources.list.d/kubernetes.list
apt-get update
apt-get install -y kubectl

echo "Setup complete! Verify installation by running:"
echo "terraform --version && ansible --version && kubectl version --client"
