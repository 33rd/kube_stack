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
kubectl apply --server-side -f https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-1.22/releases/cnpg-1.22.0.yaml

echo "Waiting for CloudNativePG operator to be ready..."
kubectl wait --for=condition=available --timeout=120s deployment/cnpg-controller-manager -n cnpg-system

kubectl apply -f "${ROOT_DIR}/db.yml"

echo "Waiting for PostgreSQL pod to be created (this might take a moment)..."
until kubectl get pod -l cnpg.io/cluster=pg-cluster 2>/dev/null | grep -q "pg-cluster"; do
  sleep 2
done

echo "Waiting for PostgreSQL pod to be Ready..."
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
