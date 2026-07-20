#!/bin/bash
set -a
source ../.env
set +a

# Define terminal colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

# Resolve directories
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." &> /dev/null && pwd)"
ENV_FILE="${ROOT_DIR}/.env"
CERTS_DIR="${ROOT_DIR}/certs"

if [ ! -f "$ENV_FILE" ]; then
    echo -e "${RED}Error: .env file not found in path ${ROOT_DIR}!${NC}"
    exit 1
fi

if [ ! -d "$CERTS_DIR" ]; then
    echo -e "${RED}Error: certs directory not found! Run generate_all_certs.sh first.${NC}"
    exit 1
fi

# Load variables from .env, ignoring commented lines
export $(grep -v '^#' "$ENV_FILE" | xargs)

echo -e "${BLUE}==>${NC} ${GREEN}Importing secrets and certificates to Kubernetes...${NC}"

# 1. Create the generic secret (Dashboards and Logstash read passwords from here)
echo "Importing stack-secrets..."
kubectl create secret generic stack-secrets \
  --from-literal=opensearch-password="${OPENSEARCH_INITIAL_ADMIN_PASSWORD}" \
  --dry-run=client -o yaml | kubectl apply -f -

# 2. Generate OpenSearch internal_users.yml on the fly with the secure hash
echo "Importing OpenSearch internal users (hash)..."
cat <<EOF > /tmp/internal_users.yml
_meta:
  type: "internalusers"
  config_version: 2

admin:
  hash: "${OPENSEARCH_ADMIN_HASH}"
  reserved: true
  backend_roles:
  - "admin"
  description: "Admin user"
EOF

# Apply the generated file as a Kubernetes Secret
kubectl create secret generic opensearch-internal-users \
  --from-file=internal_users.yml=/tmp/internal_users.yml \
  --dry-run=client -o yaml | kubectl apply -f -

# Clean up the temporary file
rm /tmp/internal_users.yml

# 3. Import Certificates
# This matches the volumeMounts in opensearch.yml
echo "Importing OpenSearch certificates..."
kubectl create secret generic opensearch-certs \
  --from-file="${CERTS_DIR}/root-ca.pem" \
  --from-file="${CERTS_DIR}/transport.pem" \
  --from-file="${CERTS_DIR}/transport-key.pem" \
  --from-file="${CERTS_DIR}/http.pem" \
  --from-file="${CERTS_DIR}/http-key.pem" \
  --dry-run=client -o yaml | kubectl apply -f -

echo -e "${GREEN}Secrets and certificates successfully imported and secured in the cluster!${NC}"
