#!/bin/bash

# Define terminal colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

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

# Clean up
rm /tmp/secret.toml

echo -e "${GREEN}Chainlink database secret successfully imported to the cluster!${NC}"
