# Kubernetes Infrastructure Stack (K3s)

This repository contains a full infrastructure stack migrated to Kubernetes (K3s). It includes OpenSearch, CloudNativePG (PostgreSQL), Chainlink, Node.js applications, and monitoring tools.

The instructions below outline the exact steps to deploy this stack from scratch on a clean, freshly provisioned Linux environment.

---

## Architecture & Node Roles

For production workloads and proper High Availability (HA) for stateful applications like CloudNativePG and OpenSearch, a **3-node cluster** is highly recommended.

* **1x Master Node (Control Plane):** Runs the K3s API server and database. By default in K3s, the master node also acts as a worker and runs application pods.
* **2x Worker Nodes (Agents):** Dedicated to running application workloads. Adding two workers ensures that if one node fails, your database and OpenSearch clusters remain operational.

## Prerequisites

* **OS:** Clean Ubuntu/Debian server instances.
* **Access:** `root` or `sudo` privileges on all nodes.
* **Hardware:** Minimum 4 CPU cores and 8GB RAM per node recommended.
* **Ports:** Ensure ports `22`, `80`, `443`, `6443`, `8472` (UDP), `10250`, and `51820` (UDP) are open in your cloud firewall between the nodes.

---

## Deployment Steps

⚠️ **Important:** Please follow these steps in the exact order presented.

### 1. Repository Setup (On Master Node)

Clone this repository to your clean Master node instance and navigate into it:

```bash
git clone https://github.com/33rd/kube_stack.git
cd kube_stack
chmod +x scripts/*.sh

```

### 2. Master Node Setup

The `prepare_node.sh` script automates the installation of base dependencies, configures the firewall, disables swap memory, and sets kernel parameters (`sysctl`).

Run the preparation script on the **Master Node**:

```bash
sudo ./scripts/prepare_node.sh

```

Install the K3s Server (Control Plane):

```bash
curl -sfL https://get.k3s.io | sh -

```

Configure `kubectl` access for your current user to avoid TLS errors:

```bash
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown $(id -u):$(id -g) ~/.kube/config
chmod 600 ~/.kube/config

```

Verify the Master node is ready:

```bash
kubectl get nodes

```

### 3. Worker Node Setup (Repeat for each Worker)

First, clone the repository on your **Worker Node** and run the preparation script just like on the master:

```bash
chmod +x scripts/*.sh
sudo ./scripts/prepare_node.sh

```

To join the worker to the cluster, you need the **Node Token** from the Master. Run this on the **Master Node** to get the token:

```bash
sudo cat /var/lib/rancher/k3s/server/node-token

```

Now, on the **Worker Node**, run the K3s agent installer. Replace `<MASTER_IP>` with the master node's internal IP address, and `<NODE_TOKEN>` with the token you just retrieved:

```bash
curl -sfL https://get.k3s.io | K3S_URL=https://<MASTER_IP>:6443 K3S_TOKEN=<NODE_TOKEN> sh -

```

Go back to your **Master Node** and verify all nodes have joined successfully:

```bash
kubectl get nodes

```

### 4. Environment Configuration (On Master Node)

Back on the Master node, open the `.env` file:

```bash
nano .env

```

**Critical: OpenSearch Hash Generation**
Generate a secure Bcrypt hash for the OpenSearch admin user:

```bash
kubectl run hash-generator --rm -i --tty --image opensearchproject/opensearch:2.19.6 --restart=Never -- bash -c "sh /usr/share/opensearch/plugins/opensearch-security/tools/hash.sh -p YOUR_SECURE_PASSWORD"

```

Copy the output and paste it into the `.env` file. **It must be enclosed in single quotes**:

```env
OPENSEARCH_ADMIN_HASH='<YOUR_GENERATED_HASH>'

```

Fill in the remaining credentials (Chainlink API, Keystore, database passwords, etc.) and save the file.

### 5. Certificate Generation

Generate the local Certificate Authority (CA) and all required service certificates:

```bash
./scripts/generate_all_certs.sh

```

### 6. Core Secrets Initialization

Import your environment variables and certificates securely into the Kubernetes cluster:

```bash
./scripts/import_k8s_secrets.sh

```

### 7. Database Deployment

Deploy the CloudNativePG operator and your database cluster **first**.

```bash
kubectl apply -f db.yml

```

**Wait for the database to be ready:**

```bash
kubectl get pods -w

```

Wait until the database pods (e.g., `pg-cluster-app-1`) show `1/1` under the READY column. Press `Ctrl+C` to exit watch mode.

### 8. Chainlink Secret Generation

Extract the auto-generated DB password and format it into the Kubernetes Secret `chainlink-secret-toml`.

```bash
./scripts/generate_chainlink_secret.sh

```

### 9. Deploy the Rest of the Stack

Deploy OpenSearch, Chainlink, and the remaining infrastructure:

```bash
kubectl apply -f opensearch.yml
<<<<<<< HEAD
# Apply other manifests when ready
# kubectl apply -f -
=======
kubectl apply -f chainlink.yml
# Apply other manifests as needed:
# kubectl apply -f monitoring.yml
>>>>>>> 900163b70d3490a5113f3c9db53ed1a9edb8abd3

```

---

## Verification & Management

Use the following commands on the Master node to monitor your cluster.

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
