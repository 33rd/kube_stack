# Kubernetes Cluster Deployment Guide

This repository contains a full infrastructure stack migrated to Kubernetes (K3s). It includes OpenSearch, CloudNativePG (PostgreSQL), Chainlink, Node.js applications, and monitoring tools.

The instructions below outline the exact steps to deploy this stack from scratch on a clean, freshly provisioned Linux instance.

---

## Prerequisites

* **OS:** Clean Ubuntu/Debian server instance.
* **Access:** `root` or `sudo` privileges.
* **Hardware:** Minimum 4 CPU cores and 8GB RAM recommended (due to OpenSearch and Database requirements).
* **Ports:** Ensure ports `22`, `80`, `443`, `6443`, `8472` (UDP), `10250`, and `51820` (UDP) are open in your cloud firewall.

---

## Deployment Steps

### 1. Repository Setup

Clone this repository to your clean instance and navigate into it:

```bash
git clone https://github.com/33rd/kube_stack.git
cd kube_stack

```

Ensure the shell scripts are executable:

```bash
chmod +x scripts/*.sh

```

### 2. Node Preparation & K3s Installation

The `prepare_node.sh` script automates the installation of base dependencies, configures the firewall, disables swap memory, sets kernel parameters (`sysctl`) required by OpenSearch, and installs the K3s cluster.

Run the script as root:

```bash
sudo ./scripts/prepare_node.sh

```

> Note: The script configures an alias `k` for `kubectl`. You may need to log out and log back in, or run `source ~/.bashrc` to use the alias in your current session.

### 3. Environment Configuration

The preparation script automatically copies `.env.template` to `.env` if it does not exist. You must configure your secrets before proceeding.

Open the `.env` file:

```bash
nano .env

```

**Critical: OpenSearch Hash Generation**
You need to generate a secure Bcrypt hash for the OpenSearch admin user. Since K3s is now running, generate the hash using this temporary pod command:

```bash
kubectl run hash-generator --rm -i --tty --image opensearchproject/opensearch:2.19.6 --restart=Never -- bash -c "sh /usr/share/opensearch/plugins/opensearch-security/tools/hash.sh -p YOUR_SECURE_PASSWORD"

```

Copy the output hash and paste it into the `.env` file. **It must be enclosed in single quotes** to prevent bash from misinterpreting the `$` symbols:

```env
OPENSEARCH_ADMIN_HASH='<YOUR_GENERATED_HASH>'

```

Fill in the remaining database credentials and API URLs in the `.env` file, then save and exit.

### 4. Certificate Generation

The stack relies on secure TLS communication. Generate the local Certificate Authority (CA) and all required service certificates (OpenSearch, PostgreSQL, Node, etc.).

Run the certificate generator:

```bash
./scripts/generate_all_certs.sh

```

This creates a `certs/` directory in the repository root containing all necessary `.pem` and `.key` files.

### 5. Kubernetes Secrets Initialization

With the `.env` configured and certificates generated, import them securely into the Kubernetes cluster. This script creates the `stack-secrets`, `opensearch-internal-users`, and `opensearch-certs` objects.

```bash
./scripts/import_k8s_secrets.sh

```

### 6. Database Deployment & Secret Generation

Deploy the CloudNativePG operator and your database cluster first, as other applications depend on it.

```bash
kubectl apply -f db.yml

```

Wait for the database cluster to initialize and become ready. Once the database has generated its internal passwords, run the Chainlink secret generator to extract the DB password and format it into `secret.toml`:

```bash
./scripts/generate_chainlink_secret.sh

```

### 7. Deploying the Stack

You are now ready to deploy OpenSearch and the rest of the infrastructure.

```bash
kubectl apply -f opensearch.yml
# Apply other manifests as needed:
# kubectl apply -f monitoring.yml
# kubectl apply -f chainlink.yml

```

---

## Verification & Management

Use the following commands to monitor the health and status of your cluster.

**Check all running pods:**

```bash
kubectl get pods -A

```

**Watch the OpenSearch startup logs:**

```bash
kubectl logs -f statefulset/opensearch

```

**Check Persistent Volume Claims (PVCs):**

```bash
kubectl get pvc

```

**Restart a StatefulSet (e.g., to apply new configurations):**

```bash
kubectl rollout restart statefulset opensearch

```
