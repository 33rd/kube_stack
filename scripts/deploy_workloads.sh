#!/bin/bash
# Installs Kubernetes application-layer components in the correct order.

if [ ! -f ".env" ]; then
    echo "Error: .env file not found. Copy .env.template to .env and fill it out first."
    exit 1
fi

echo "1. Generating certificates..."
./scripts/all_certs_generate.sh

echo "2. Importing base secrets to the cluster..."
./scripts/import_k8s_secrets.sh

echo "3. Installing CloudNativePG operator and database cluster..."
# CRDs must be applied before the actual database creation
kubectl apply --server-side -f https://raw.githubusercontent.com/cloudnative-pg/cloudnative-pg/release-1.22/releases/cnpg-1.22.1.yaml
kubectl apply -f db.yml

echo "Waiting for the database to be ready (this might take a moment)..."
kubectl wait --for=condition=Ready pod -l cnpg.io/cluster=pg-cluster --timeout=300s

echo "4. Generating Chainlink secrets from the database..."
./scripts/generate_chainlink_secrets.sh

echo "5. Installing the rest of the infrastructure components..."
# RBAC must be installed before Beat agents
kubectl apply -f beats-rbac.yml

kubectl apply -f opensearch.yml
kubectl apply -f dashboards.yml
kubectl apply -f logstash.yml
kubectl apply -f filebeat.yml
kubectl apply -f metricbeat.yml
kubectl apply -f prometheus.yml
kubectl apply -f chainlink.yml

echo "Deployment complete! Check pod status with: kubectl get pods -A"
