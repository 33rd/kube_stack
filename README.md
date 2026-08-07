Paste the following configuration. Replace the <PLACEHOLDERS> with your actual infrastructure details:

# The Bastion / Hypervisor Host
Host jump-host
    HostName <HYPERVISOR_PUBLIC_IP_OR_DOMAIN>
    User <HYPERVISOR_USER>
    Port <SSH_PORT>
    IdentityFile ~/.ssh/id_ed25519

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

# General rule for the internal KVM Subnet (e.g., 192.168.122.*)
Host <KVM_SUBNET>.*
    User ubuntu
    ProxyJump jump-host
    IdentityFile ~/.ssh/id_ed25519
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
