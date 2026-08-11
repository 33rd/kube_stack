#!/bin/bash
# Prepares and deploys the infrastructure layer using Terraform and Ansible.

INFRA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../infra" &> /dev/null && pwd)"
ENV_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." &> /dev/null && pwd)/.env"

if [ ! -f "$ENV_FILE" ]; then
    echo "Error: .env file not found."
    exit 1
fi

# Load environment variables
set -a
source "$ENV_FILE"
set +a

cd "$INFRA_DIR" || exit

echo "1. Templating Terraform files..."
envsubst '${HYPERVISOR_USER} ${HYPERVISOR_IP} ${HYPERVISOR_PORT} ${SSH_PRIVATE_KEY_PATH}' < provider.tf.template > provider.tf
envsubst '${SSH_PUBLIC_KEY_PATH}' < k3s.tf.template > k3s.tf

echo "2. Applying Terraform infrastructure..."
terraform init
terraform apply -auto-approve

echo "3. Extracting dynamic IPs..."
export MASTER_IP=$(terraform output -raw master_ip)
export WORKER_1_IP=$(terraform output -json worker_ips | jq -r '.[0]')
export WORKER_2_IP=$(terraform output -json worker_ips | jq -r '.[1]')

if [ -z "$MASTER_IP" ] || [ -z "$WORKER_1_IP" ]; then
    echo "Error: Failed to fetch IPs from Terraform outputs."
    exit 1
fi

echo "Master IP: $MASTER_IP"
echo "Worker IPs: $WORKER_1_IP, $WORKER_2_IP"

echo "Waiting for SSH to become available on the new nodes (45 seconds)..."
sleep 45

echo "4. Templating Ansible files..."
envsubst '${MASTER_IP} ${WORKER_1_IP} ${WORKER_2_IP} ${HYPERVISOR_USER} ${HYPERVISOR_IP} ${HYPERVISOR_PORT} ${SSH_PRIVATE_KEY_PATH}' < inventory.ini.template > inventory.ini
envsubst '${MASTER_IP}' < playbook.yml.template > playbook.yml

echo "5. Running Ansible playbook..."
export ANSIBLE_HOST_KEY_CHECKING=False
ansible-playbook -i inventory.ini playbook.yml

echo "======================================================"
echo "Infrastructure deployment complete!"
echo "Master Node IP: $MASTER_IP"
echo "======================================================"
echo "Next step: Establish your SSH tunnel to the Master IP"
echo "and then run scripts/deploy_workloads.sh"
