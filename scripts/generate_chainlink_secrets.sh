#!/bin/bash

# Define terminal colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

# Resolve root directory dynamically
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." &> /dev/null && pwd)"
ENV_FILE="${ROOT_DIR}/.env"

# Load environment variables securely
if [ -f "$ENV_FILE" ]; then
    set -a
    source "$ENV_FILE"
    set +a
else
    echo -e "${RED}Error: .env file not found at ${ENV_FILE}!${NC}"
    exit 1
fi

echo -e "${BLUE}==>${NC} ${GREEN}Fetching database password and generating Chainlink secret...${NC}"

# Fetch the generated password from the CloudNativePG secret
DB_PASS=$(kubectl get secret pg-cluster-app -o jsonpath="{.data.password}" 2>/dev/null | base64 -d)

if [ -z "$DB_PASS" ]; then
    echo -e "${RED}Error: Failed to fetch the database password.${NC}"
    echo "Is CloudNativePG installed and db.yml applied?"
    exit 1
fi

# Generate secret.toml dynamically in /tmp
cat <<EOF > /tmp/secret.toml
[Database]
URL = 'postgresql://app:${DB_PASS}@pg-cluster-rw:5432/app'
EOF

# Apply directly to Kubernetes as a Secret
kubectl create secret generic chainlink-secret-toml \
  --from-file=secret.toml=/tmp/secret.toml \
  --dry-run=client -o yaml | kubectl apply -f -

# Clean up temporary secret
rm /tmp/secret.toml

# Create API credentials
echo -e "${CHAINLINK_API_EMAIL}\n${CHAINLINK_API_PASSWORD}" > /tmp/api.txt
kubectl create secret generic api-credentials \
  --from-file=api=/tmp/api.txt \
  --dry-run=client -o yaml | kubectl apply -f -
rm /tmp/api.txt

# Create Keystore password
echo -n "${CHAINLINK_KEYSTORE_PASSWORD}" > /tmp/password.txt
kubectl create secret generic keystore-password \
  --from-file=password=/tmp/password.txt \
  --dry-run=client -o yaml | kubectl apply -f -
rm /tmp/password.txt

echo -e "${GREEN}Chainlink database secret successfully imported to the cluster!${NC}"

echo "Generating Chainlink config.toml..."
cat <<EOF > /tmp/config.toml
[Log]
Level = 'info'

[WebServer]
AllowOrigins = '\*'
SecureCookies = false

[WebServer.TLS]
HTTPSPort = 0

[[EVM]]
ChainID = '${CHAINLINK_CHAIN_ID}'

[[EVM.Nodes]]
Name = 'Primary RPC'
WSURL = '${WSURL}'
HTTPURL = '${HTTPURL}'
EOF

# Export to cluster as a ConfigMap
kubectl create configmap chainlink-config \
  --from-file=config.toml=/tmp/config.toml \
  --dry-run=client -o yaml | kubectl apply -f -

# Final cleanup
rm /tmp/config.toml

echo -e "${GREEN}Chainlink config generated and applied!${NC}"
