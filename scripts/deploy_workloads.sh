#!/bin/bash
# Installs Kubernetes application-layer components in the correct order.

# Resolve the absolute path to the repository root
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." &> /dev/null && pwd)"

if [ ! -f "${ROOT_DIR}/.env" ]; then
    echo "Error: .env file not found in ${ROOT_DIR}. Copy .env.template to .env and fill it out first."
    exit 1
fi

echo "1. Generating certificates..."
"${ROOT_DIR}/scripts/all_certs_generate.sh"

echo "2. Importing base secrets to the cluster..."
"${ROOT_DIR}/scripts/import_k8s_secrets.sh"

echo "3. Installing CloudNativePG operator and database cluster..."
kubectl apply --server-side -f https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-1.22/releases/cnpg-1.22.1.yaml
kubectl apply -f "${ROOT_DIR}/db.yml"

echo "Waiting for the database to be ready (this might take a moment)..."
kubectl wait --for=condition=Ready pod -l cnpg.io/cluster=pg-cluster --timeout=300s

echo "4. Generating Chainlink secrets from the database..."
"${ROOT_DIR}/scripts/generate_chainlink_secrets.sh"

echo "5. Installing the rest of the infrastructure components..."
kubectl apply -f "${ROOT_DIR}/beats-rbac.yml"
kubectl apply -f "${ROOT_DIR}/opensearch.yml"
kubectl apply -f "${ROOT_DIR}/dashboards.yml"
kubectl apply -f "${ROOT_DIR}/logstash.yml"
kubectl apply -f "${ROOT_DIR}/filebeat.yml"
kubectl apply -f "${ROOT_DIR}/metricbeat.yml"
kubectl apply -f "${ROOT_DIR}/prometheus.yml"
kubectl apply -f "${ROOT_DIR}/chainlink.yml"

echo "Deployment complete! Check pod status with: kubectl get pods -A"
