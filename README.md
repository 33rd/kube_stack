# kube_stack

Infrastructure as Code (IaC) and Kubernetes manifests for deploying a K3s cluster and stateful workloads on a KVM/libvirt host.

This project is a re-implementation of a production Docker Swarm stack (HAProxy, replicated PostgreSQL, Ceph, and blockchain nodes) migrated onto K3s with Terraform and Ansible. The focus is on repeatable provisioning, network isolation, and automated deployment of stateful services (CloudNativePG, OpenSearch, Prometheus, Elastic Beats, and Chainlink).

The deployment is split into two layers:

1. **Infrastructure and OS:** Terraform provisions KVM/libvirt VMs over `qemu+ssh://`, and Ansible configures the nodes and bootstraps K3s.
2. **Workloads:** Kubernetes manifests are applied with `kubectl` from the local management machine over an SSH tunnel.

## Architecture and trade-offs

The cluster runs three VMs on a single Linux KVM/libvirt host:

- **1 control plane (`k3s-master`):** runs the Kubernetes API server, cluster control plane, and lightweight workloads.
- **2 workers (`k3s-worker-1`, `k3s-worker-2`):** run application workloads and database replicas.

Running a single control plane node on one physical host is an intentional resource trade-off for lab and testing use rather than full control-plane HA. Workload scheduling and database replication still run across the two worker nodes.

All VMs sit on an isolated internal libvirt bridge (for example, `192.168.122.x`) with no direct external exposure. Terraform connects to the host over `qemu+ssh://`, Ansible reaches the VMs through the KVM host via SSH ProxyJump, and `kubectl` reaches the API server through a local SSH tunnel on port `6443`.

## Requirements

**KVM host:**

- Linux server running KVM/libvirt (Ubuntu 22.04/24.04 LTS or Debian 12)
- 8+ CPU cores
- 32 GB RAM minimum (64 GB recommended for the full stack)
- 200 GB+ SSD/NVMe storage for the libvirt pool

**Local management machine:**

- Linux or WSL2 (Ubuntu/Debian)
- OpenSSH client and an SSH keypair with the public key in `~/.ssh/authorized_keys` on the KVM host

## Configuration

Clone the repository and install the local tooling (Terraform, Ansible, `genisoimage` for cloud-init, and `kubectl`):

```bash
git clone https://github.com/33rd/kube_stack.git
cd kube_stack
chmod +x scripts/*.sh
sudo ./scripts/setup_infra_wsl.sh
```

If you do not already have a keypair, generate one and add `~/.ssh/id_ed25519.pub` to `~/.ssh/authorized_keys` on the KVM host:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""
```

Add the KVM host as `jump-host` in `~/.ssh/config` (`chmod 600 ~/.ssh/config`):

```sshconfig
Host jump-host
    HostName <HYPERVISOR_PUBLIC_IP_OR_DOMAIN>
    User <HYPERVISOR_USER>
    Port <SSH_PORT>
    IdentityFile ~/.ssh/id_ed25519
```

Create `.env` from the template and populate `HYPERVISOR_USER`, `HYPERVISOR_IP`, `HYPERVISOR_PORT`, database passwords, and Chainlink credentials:

```bash
cp .env.template .env
```

**OpenSearch password hash:** `.env` takes a bcrypt hash for the OpenSearch admin user. You can leave the placeholder during initial provisioning, then generate a custom hash once the cluster is reachable and paste it into `.env` wrapped in single quotes (`'...'`) so `$` characters in the bcrypt string are not expanded by the shell:

```bash
kubectl run hash-generator --rm -i --tty --image opensearchproject/opensearch:2.19.6 --restart=Never -- bash -c "sh /usr/share/opensearch/plugins/opensearch-security/tools/hash.sh -p YOUR_SECURE_PASSWORD"
```

## Provisioning

Run the infrastructure script from the repository root:

```bash
./scripts/deploy_infra.sh
```

The script handles the full VM and cluster bootstrap:

1. Renders `provider.tf` and `k3s.tf` from templates using `.env`.
2. Runs Terraform to provision `k3s-master`, `k3s-worker-1`, and `k3s-worker-2`.
3. Queries the hypervisor for the dynamically assigned internal VM IPs.
4. Generates `inventory.ini` and `playbook.yml` with those IPs and SSH ProxyCommand settings.
5. Runs Ansible to configure the OS (firewall, swap disabled, `sysctl`) and install K3s.

Note the `k3s-master` internal IP printed at the end of the run.

## Cluster access

Fetch kubeconfig from `k3s-master` via `jump-host` and open a background SSH tunnel for port `6443`:

```bash
mkdir -p ~/.kube
ssh -J jump-host -i ~/.ssh/id_ed25519 ubuntu@<MASTER_INTERNAL_IP> "sudo cat /etc/rancher/k3s/k3s.yaml" > ~/.kube/config
chmod 600 ~/.kube/config
ssh -f -N -L 6443:<MASTER_INTERNAL_IP>:6443 jump-host
```

Verify that all three nodes are `Ready`:

```bash
kubectl get nodes
```

## Workloads

Deploy the application stack in dependency order:

```bash
./scripts/deploy_workloads.sh
```

Execution order inside `deploy_workloads.sh`:

1. Generate local CA and service certificates (`scripts/all_certs_generate.sh`).
2. Import Kubernetes secrets and certificates (`scripts/import_k8s_secrets.sh`).
3. Deploy the CloudNativePG operator and PostgreSQL cluster (`db.yml`).
4. Wait for the PostgreSQL pods to reach `Ready`.
5. Extract database credentials and create Chainlink secrets (`scripts/generate_chainlink_secrets.sh`).
6. Deploy OpenSearch, OpenSearch Dashboards, Logstash, Elastic Beats, Prometheus, and Chainlink.

Check workload status:

```bash
kubectl get pods -A
```

## Troubleshooting

### Stuck SSH tunnel on port 6443

If `kubectl` loses connectivity or opening the tunnel fails with `Address already in use`, a stale background SSH process is holding local port `6443`:

```bash
pkill -f "ssh -f -N -L 6443"
```

If the port is still occupied, inspect the PID and terminate it directly:

```bash
sudo lsof -i :6443
kill -9 <PID>
```
