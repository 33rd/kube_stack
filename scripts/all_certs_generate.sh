#!/bin/bash

# Define terminal colors
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

# Resolve the repository root directory
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." &> /dev/null && pwd)"
CERTS_DIR="${ROOT_DIR}/certs"
TMP_DIR="${ROOT_DIR}/tmp_certs"

# Root CA settings
CA_CN="Fidos Root CA"
O="Fidos Oy"
C="FI"
DAYS=3650

echo -e "${BLUE}==>${NC} ${GREEN}Initializing Certificate Generation...${NC}"

# Create directories
mkdir -p "$CERTS_DIR"
mkdir -p "$TMP_DIR"
cd "$TMP_DIR" || exit

echo "1. Generating Root CA..."
openssl genrsa -out rootCA.key 4096
openssl req -x509 -new -nodes -key rootCA.key -sha256 -days $DAYS -out rootCA.crt \
    -subj "/C=$C/O=$O/CN=$CA_CN"

# Copy root CA to the final certs folder immediately
cp rootCA.crt "$CERTS_DIR/root-ca.pem"

# --- HELPER FUNCTION FOR CERTIFICATE GENERATION ---
# Usage: gen_cert <file_prefix> <CommonName> <SAN_names_comma_separated>
gen_cert() {
    local PREFIX=$1
    local CN=$2
    local SANS=$3

    local CERT_FILE="${CERTS_DIR}/${PREFIX}.pem"
    local KEY_FILE="${CERTS_DIR}/${PREFIX}-key.pem"

    echo "Generating: $CERT_FILE"

    openssl genrsa -out "$KEY_FILE" 2048
    openssl req -new -key "$KEY_FILE" -out temp.csr -subj "/C=$C/O=$O/CN=$CN"

    # Format the SAN extension file
    echo "subjectAltName = @alt_names" > extfile.cnf
    echo "[alt_names]" >> extfile.cnf

    # Split comma-separated SANs into lines
    IFS=',' read -ra ADDR <<< "$SANS"
    local count=1
    for i in "${ADDR[@]}"; do
        echo "DNS.$count = $i" >> extfile.cnf
        count=$((count + 1))
    done

    openssl x509 -req -in temp.csr -CA rootCA.crt -CAkey rootCA.key -CAcreateserial \
        -out "$CERT_FILE" -days 365 -sha256 -extfile extfile.cnf

    rm temp.csr extfile.cnf
}

echo "2. Generating service certificates..."

# OpenSearch Core (Transport & HTTP)
# These names match what the opensearch.yml expects
gen_cert "transport" "opensearch-transport" "opensearch-cluster-headless,opensearch-0,opensearch-1,opensearch-2,localhost"
gen_cert "http" "opensearch-http" "opensearch,localhost"

# OpenSearch Admin (For running securityadmin.sh if needed later)
gen_cert "admin" "A" "localhost"

# Other infrastructure components
gen_cert "nodejs" "nodejs" "nodejs,localhost"
gen_cert "postgres" "pg-0" "pg-0,pg-1,pg-2,localhost"
gen_cert "chainlink" "chainlink" "chainlink,localhost"
gen_cert "prometheus" "prometheus" "prometheus,localhost"
gen_cert "portainer" "portainer" "portainer,localhost"
gen_cert "filebeat" "filebeat" "filebeat,localhost"
gen_cert "logstash" "logstash" "logstash,localhost"

echo "3. Cleaning up temporary files..."
cd "$ROOT_DIR" || exit
rm -rf "$TMP_DIR"

echo -e "${GREEN}All certificates successfully generated in the '${CERTS_DIR}' directory.${NC}"
