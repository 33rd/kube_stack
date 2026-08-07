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

### 1. Install Required Tooling

Clone this repository and run the setup script. This script installs Terraform, Ansible, `genisoimage` (required for KVM cloud-init), and `kubectl`.

```bash
git clone https://github.com/YOUR_GITHUB_USERNAME/kube_stack.git
cd kube_stack
chmod +x scripts/*.sh
sudo ./scripts/setup_infra_wsl.sh

```

### 2. Generate SSH Keys

If you do not already have an SSH key on your local machine, generate one:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""

```

*(Ensure the contents of `~/.ssh/id_ed25519.pub` are added to the `~/.ssh/authorized_keys` file on your Hypervisor).*

### 3. Configure Initial Bastion SSH Access

At this stage, you only know the IP address of your Hypervisor. Create or edit your SSH config:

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

## Phase 2: Infrastructure Provisioning

With the tooling installed and the hypervisor reachable, we will instruct Terraform to create the virtual machines.

### 1. Create the Virtual Machines

Navigate to the directory containing your Terraform files (e.g., `infra/`) and initialize the provider:

```bash
terraform init
terraform apply

```

Review the planned changes and type `yes`.

### 2. Retrieve Internal IP Addresses

Once Terraform finishes, it will assign internal network IPs to your new virtual machines. Depending on your Terraform configuration, these will be printed as outputs in your terminal (e.g., `192.168.122.x`). Write down the IP addresses assigned to:

* The Master Node
* Worker Node 1
* Worker Node 2

*(If Terraform does not output them automatically, you can find them by logging into your hypervisor and running `virsh net-dhcp-leases default`).*

---

## Phase 3: Finalize SSH Config & Install K3s

Now that the virtual machines exist and you know their IP addresses, you must update your local configurations so Ansible can connect to them.

### 1. Update SSH Config with Internal Nodes

Open your SSH config again:

```bash
nano ~/.ssh/config

```

Append the routing rules for the internal VMs. Replace the `<PLACEHOLDERS>` with the IPs you retrieved from Terraform:

```sshconfig
# Internal K3s Nodes (Routed through jump-host)
Host k3s-master
    HostName <MASTER_INTERNAL_IP>
    User ubuntu
    ProxyJump jump-host
    IdentityFile ~/.ssh/id_ed25519

Host k3s-worker-1
    HostName <WORKER_1_INTERNAL_IP>
    User ubuntu
    ProxyJump jump-host
    IdentityFile ~/.ssh/id_ed25519

Host k3s-worker-2
    HostName <WORKER_2_INTERNAL_IP>
    User ubuntu
    ProxyJump jump-host
    IdentityFile ~/.ssh/id_ed25519

# General rule for the internal KVM Subnet
Host <KVM_SUBNET>.*
    User ubuntu
    ProxyJump jump-host
    IdentityFile ~/.ssh/id_ed25519
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null

```

### 2. Update Ansible Inventory

Open your `inventory.ini` file and replace the placeholder IP addresses with your new VM IPs.

### 3. Run the Ansible Playbook

With routing established, run the playbook to configure the operating systems and install the K3s cluster:

```bash
ansible-playbook -i inventory.ini playbook.yml

```

---

## Phase 4: Kubectl Configuration & SSH Tunneling

To manage the Kubernetes cluster from your local machine, you must securely fetch the cluster authentication config and tunnel the API traffic.

### 1. Fetch the Kubeconfig

Run the following commands locally to fetch the config from the master node over SSH:

```bash
mkdir -p ~/.kube
ssh k3s-master "sudo cat /etc/rancher/k3s/k3s.yaml" > ~/.kube/config

```

### 2. Point Kubectl to the Local Tunnel

Modify the configuration so `kubectl` points to your `localhost` instead of the internal, unreachable master IP:

```bash
sed -i 's/127.0.0.1/127.0.0.1/g' ~/.kube/config  # If the fetched IP was different, replace the first IP with 127.0.0.1.
chmod 600 ~/.kube/config

```

### 3. Start the SSH Tunnel

Establish a background SSH tunnel that forwards port `6443` from your local machine to the master node inside the hypervisor network:

```bash
ssh -f -N -L 6443:<MASTER_INTERNAL_IP>:6443 jump-host

```

*(Tip: To make this persistent on reboot/terminal launch, add `pgrep -f "ssh -N jump-host" > /dev/null || ssh -f -N -L 6443:<MASTER_INTERNAL_IP>:6443 jump-host` to your `~/.bashrc`)*.

Test your connection:

```bash
kubectl get nodes

```

You should see all three nodes listed with a status of `Ready`.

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
