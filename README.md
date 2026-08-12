# Kube Stack - K3s Infrastructure & Workloads

This repository contains the complete Infrastructure as Code (IaC) and Kubernetes manifests to deploy a highly available K3s cluster from scratch. The stack includes **OpenSearch**, **CloudNativePG (PostgreSQL)**, **Chainlink**, and comprehensive monitoring tools (**Prometheus**, **Elastic Beats**).

The deployment is split into two logical layers:

1. **Infrastructure & OS Layer:** Provisioned via **Terraform** (creating KVM/libvirt virtual machines) and configured via **Ansible** (installing and clustering K3s).
2. **Application Layer:** Managed via **Kubernetes Manifests** (`kubectl`) applied from your local management machine.

---

## 🏗️ Architecture Overview

The infrastructure is designed to run on a Linux-based KVM/libvirt hypervisor. It deploys a 3-node cluster to ensure High Availability (HA) for stateful applications.

* **1x Master Node (Control Plane):** Manages the cluster, API server, and lightweight workloads.
* **2x Worker Nodes:** Dedicated to running heavy application workloads and database replicas.

For security, the KVM virtual machines reside on an internal network. All traffic from your local management machine (e.g., WSL, macOS, or Linux desktop) is routed securely through a Bastion/Jump Host via SSH ProxyJump. Kubernetes API traffic is forwarded via a local SSH tunnel.

---

## 📋 Prerequisites

Before starting, ensure your environments meet the following requirements.

### Hardware Requirements (Hypervisor)

You need a physical server or a bare-metal cloud instance running a KVM/libvirt daemon.

* **CPU:** 8+ Cores (Modern AMD or Intel)
* **RAM:** 32GB+ Minimum (64GB+ Recommended for full stack + databases)
* **Storage:** 200GB+ SSD/NVMe (Provisioned for the KVM storage pool)
* **OS:** Ubuntu 22.04/24.04 LTS or Debian 12 recommended.

### Software Requirements (Local Management Machine)

Your local machine (where you run these scripts from) needs the following:

* A Linux environment (Ubuntu/Debian or WSL2 on Windows).
* `ssh` client with a generated keypair.

---

## Phase 1: Local Environment Preparation

A fresh Linux/WSL instance requires specific tooling and an initial SSH connection to your hypervisor.

### What is the Hypervisor and why do wI use this term?
In virtualized infrastructure, a **Hypervisor** (also known as a Virtual Machine Monitor) is the physical host machine running low-level software—in our case, Linux with **KVM/libvirt**—that creates, runs, and manages virtual machines (VMs). 

We refer to this host as the **Hypervisor** (or **Jump Host** / **Bastion**) because:
1. **It hosts the infrastructure:** Terraform connects directly to its KVM daemon (`qemu+ssh://`) to provision the actual K3s Master and Worker VMs inside its private network.
2. **It acts as a secure gateway:** The created K3s VMs live on an isolated internal bridge (e.g., `192.168.122.x`) on the host. To reach them from your local machine, all SSH and Kubernetes API traffic must pass through this physical host via SSH ProxyJump.

### 1. Install Required Tooling

Clone this repository and run the setup script. This script installs Terraform, Ansible, `genisoimage` (required for KVM cloud-init), and `kubectl`.

```bash
git clone https://github.com/33rd/kube_stack.git
cd kube_stack
chmod +x scripts/*.sh
sudo ./scripts/setup_infra_wsl.sh

```

### 2. Generate SSH Keys

If you do not already have an SSH key on your local machine, generate one:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""

```

IMPORTANT!! Ensure the contents of `~/.ssh/id_ed25519.pub` are added to the `~/.ssh/authorized_keys` file on your Hypervisor

### 3. Configure Initial Bastion SSH Access

At this stage, you only know the IP address of your Hypervisor, the server that will be used to host the instances. Create or edit your SSH config:

```bash
mkdir -p ~/.ssh
nano ~/.ssh/config

```

Add the entry for your Hypervisor (Jump Host):

```sshconfig
# The Bastion / Hypervisor Host
Host jump-host
    HostName <HYPERVISOR_PUBLIC_IP_OR_DOMAIN>
    User <HYPERVISOR_USER>
    Port <SSH_PORT>
    IdentityFile ~/.ssh/id_ed25519

```

Secure the config file:

```bash
chmod 600 ~/.ssh/config

```

---

## Phase 1.5: Environment Configuration

Before provisioning the infrastructure, create your local configuration file from the provided template:

```bash
cp .env.template .env
nano .env

```

Fill in your hypervisor's SSH connection details (`HYPERVISOR_USER`, `HYPERVISOR_IP`, `HYPERVISOR_PORT`), your database passwords, and your Chainlink credentials.

**Note on OpenSearch Admin Hash:** You can keep the default hash in `.env` for now. Once the cluster is fully deployed in Phase 3, you can generate a custom password hash using:

```bash
kubectl run hash-generator --rm -i --tty --image opensearchproject/opensearch:2.19.6 --restart=Never -- bash -c "sh /usr/share/opensearch/plugins/opensearch-security/tools/hash.sh -p YOUR_SECURE_PASSWORD"

```

---

## Phase 2: Automated Infrastructure & Cluster Deployment

With `.env` populated and local tooling installed, execute the automated infrastructure script from the root of the repository:

```bash
./scripts/deploy_infra.sh

```

This script automatically:

1. Generates `provider.tf` and `k3s.tf` from templates using your `.env` variables.
2. Initializes and applies Terraform to create the K3s Master and Worker virtual machines.
3. Dynamically fetches the assigned internal IP addresses from the hypervisor.
4. Generates `inventory.ini` and `playbook.yml` with the dynamic IPs and SSH ProxyCommand rules.
5. Runs the Ansible playbook to prepare the nodes (configuring firewall, disabling swap, setting sysctl parameters) and installing the K3s cluster.

At the end of the script output, note down the printed **Master Node IP** (e.g., `192.168.122.X`).

---

## Phase 3: Kubectl Configuration & SSH Tunneling

To manage the cluster with `kubectl` from your local machine, fetch the cluster configuration and open an SSH tunnel.

### 1. Fetch Kubeconfig via Jump Host

Retrieve the cluster configuration from the Master node through your hypervisor jump host (replace `<MASTER_INTERNAL_IP>` with the IP output in Phase 2 and the ssh key with your own, if needed):

```bash
mkdir -p ~/.kube
ssh -J jump-host ~/.ssh/id_ed25519 ubuntu@<MASTER_INTERNAL_IP> "sudo cat /etc/rancher/k3s/k3s.yaml" > ~/.kube/config

```

### 2. Kubectl permissions


```bash
chmod 600 ~/.kube/config

```

### 3. Start the SSH Tunnel

Establish a background SSH tunnel that forwards local port `6443` to the Master node inside the hypervisor network:

```bash
ssh -f -N -L 6443:<MASTER_INTERNAL_IP>:6443 jump-host

```

Verify cluster connectivity:

```bash
kubectl get nodes

```

All three nodes (`k3s-master`, `k3s-worker-1`, `k3s-worker-2`) should show a `Ready` status.

---

## Phase 4: Deploying Workloads (Kube Stack)

Run the automated workload deployment script to initialize certificates, databases, OpenSearch, and Chainlink:

```bash
./scripts/deploy_workloads.sh

```

This script sequentially:

1. Generates local CA and service certificates (`scripts/all_certs_generate.sh`).
2. Imports Kubernetes secrets and certificates (`scripts/import_k8s_secrets.sh`).
3. Deploys the CloudNativePG operator and PostgreSQL cluster (`db.yml`).
4. Waits for the PostgreSQL pods to reach `Ready` state.
5. Dynamically extracts database credentials and configures Chainlink secrets (`scripts/generate_chainlink_secrets.sh`).
6. Deploys OpenSearch, OpenSearch Dashboards, Logstash, Beats, Prometheus, and Chainlink.

Verify that all pods are running across the cluster:

```bash
kubectl get pods -A

```

---

## Phase 5: Deploying Workloads (Kube Stack)

The final phase is deploying the databases, search engines, and applications into the running cluster.

### 1. Configure the Environment Variables

Copy the environment template and fill it out:

```bash
cp .env.template .env
nano .env

```

**Important - OpenSearch Hash:** You must generate a secure bcrypt hash for the OpenSearch admin user. Run this command locally, and paste the output into your `.env` file **enclosed in single quotes `''**`:

```bash
kubectl run hash-generator --rm -i --tty --image opensearchproject/opensearch:2.19.6 --restart=Never -- bash -c "sh /usr/share/opensearch/plugins/opensearch-security/tools/hash.sh -p YOUR_SECURE_PASSWORD"

```

### 2. Execute the Deployment Script

Run the automated deployment script from the root of the repository. This script handles everything in the correct order: generating CA and service certificates, importing secrets, waiting for the PostgreSQL cluster to initialize, and deploying the rest of the stack (Chainlink, OpenSearch, etc.).

```bash
./scripts/deploy_workloads.sh

```

---

## 🛠️ Cheat Sheet & Troubleshooting

Below are the most critical commands for day-to-day cluster administration.

### SSH Tunnel & Connection Issues

If `kubectl` cannot connect to the cluster or you get an "Address already in use" error when starting the SSH tunnel, a background process might be stuck holding port 6443 on your local machine.

| Command | Description |
| --- | --- |
| `pkill -f "ssh -f -N -L 6443"` | Attempts to gracefully kill all background SSH tunnels forwarding port 6443. |
| `sudo lsof -i :6443` | Finds the exact program and Process ID (PID) keeping the port busy. |
| `kill -9 <PID>` | Force-kills the stuck process (replace `<PID>` with the number from the `lsof` command). |

### Application Management (Kubectl)

| Command | Description |
| --- | --- |
| `kubectl get pods -A` | Lists all running application containers across the entire cluster. |
| `kubectl get nodes -o wide` | Verifies node health, K3s versions, and internal IP allocations. |
| `kubectl describe pod <pod-name>` | Shows detailed diagnostics for a specific pod (useful for `CrashLoopBackOff` errors). |
| `kubectl logs -f <pod-name>` | Tails the stdout logs of a specific pod in real-time. |
| `kubectl get pvc` | Lists Persistent Volume Claims (your stateful storage blocks). |
| `kubectl delete pod <pod-name>` | Forces a pod to restart (Kubernetes will automatically recreate it). |

### Infrastructure Management (Terraform)

| Command | Description |
| --- | --- |
| `terraform plan` | Previews infrastructure changes without applying them. |
| `terraform apply` | Executes infrastructure changes (e.g., provisioning more RAM/CPU to a worker). |
| `terraform destroy` | **WARNING:** Completely deletes the KVM virtual machines and all stored data. |

### OS & Node Management (Ansible)

| Command | Description |
| --- | --- |
| `ansible all -i inventory.ini -m ping` | Verifies SSH and Python connectivity to all VMs. |
| `ansible workers -i inventory.ini -a "uptime"` | Executes an ad-hoc command (like `uptime` or `df -h`) on all worker nodes. |
