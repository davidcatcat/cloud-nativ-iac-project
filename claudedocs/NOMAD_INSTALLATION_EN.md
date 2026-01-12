# Nomad Cluster Deployment Guide

The playbooks `nomad_server.yml` and `nomad_client.yml` provision a HashiCorp Nomad cluster with Consul service mesh integration and Docker/CNI support. This guide captures the workflow, key configuration points, and troubleshooting tips to help you deploy both control-plane and data-plane nodes quickly.

## Prerequisites
- Consul cluster and ACL bootstrap have been completed via `init_cluster.yml`, and tokens are stored in AWS Secrets Manager.
- Target hosts are reachable from the Ansible control node via SSH (root or sudo-enabled user).
- Client nodes must have access to Docker CE and CNI plugin repositories.
- Recommended inventory groups:
  - `NOMAD_SERVER` – Nomad control-plane nodes.
  - `NOMAD_CLIENT` – Nomad data-plane nodes.

## Quick Start

```bash
# Deploy Nomad servers
ansible-playbook -i dev.ini nomad_server.yml

# Deploy Nomad clients
ansible-playbook -i dev.ini nomad_client.yml
```

Common variables:
- `nomad_node_type`: `server` or `client` (pre-set in each playbook).
- `target_env`: Determines which Consul/Nomad tokens to read and log (override with extra-vars).
- `skip_docker_install`: Set to `true` for client lab nodes to skip Docker provisioning.

## Workflow Overview

### Server Nodes
1. **Parameter Validation** – Ensure `nomad_node_type="server"`, the `NOMAD_SERVER` group exists, and network facts are available.
2. **System Dependencies** – Install `unzip`, `curl`, `ca-certificates`, etc.
3. **User & Directories** – Create the `nomad` system account plus `/opt/nomad`, `/etc/nomad.d`, `/var/log/nomad`, etc.
4. **Binary Installation** – Download Nomad (default 1.10.3) to `/usr/local/bin/nomad`.
5. **Configuration Rendering**:
   - `nomad_server_config.hcl` (Consul ACL token, retry join, TLS/ACL settings)
   - `nomad.service` systemd unit
6. **Service Startup** – Reload systemd, start Nomad, wait for port 4646.
7. **Cluster Validation** – Query `/v1/status/leader` until a leader is elected.

### Client Nodes
1. **Parameter Validation** – Ensure `nomad_node_type="client"` and resolve the server list.
2. **System Dependencies** – Same as server.
3. **Docker Installation** – Install Docker CE, Buildx, Compose plugins; configure `/etc/docker/daemon.json`.
4. **CNI Setup** – Create `/opt/cni/{bin,config}`, download CNI plugins v1.6.2 and `consul-cni` 1.8.0, configure kernel modules and sysctls.
5. **User & Directories** – Create `nomad` user, allocation directories, host volumes (e.g. `volumes/shared`, `volumes/minio`).
6. **Configuration Rendering**:
   - `nomad_client_config.hcl` (server list, CNI paths, reserved resources)
   - `cni_bridge.conflist`
   - systemd service unit
7. **Service Startup** – Start Nomad, wait for port 4646, verify node registration.

## Key Variables

| Category | Variable | Default Source | Description |
|----------|----------|----------------|-------------|
| General | `nomad_version` | `roles/nomad/defaults/main.yml` | Nomad release to install |
| General | `nomad_data_dir` | `group_vars/all.yml` | Nomad data directory (`/opt/nomad`) |
| General | `nomad_consul_address` | `roles/nomad/defaults/main.yml` | Consul API address for service registration/ACL |
| Server | `nomad_server_bootstrap_expect` | `roles/nomad/defaults/main.yml` | Expected server count (auto-derived from inventory) |
| Server | `nomad_server_encrypt` | `roles/nomad/defaults/main.yml` | Gossip encryption key (empty by default) |
| Client | `nomad_server_addresses` | Playbook generated | Server RPC endpoints (`IP:4647`) |
| Client | `nomad_client_enabled` | `roles/nomad/defaults/main.yml` | Enable client mode |
| Client | `nomad_client_node_class` | same as above | Node class for job constraints |
| CNI | `cni_plugin_version` | `roles/nomad/defaults/main.yml` | CNI plugins version |
| Docker | `nomad_docker_insecure_registries` | `group_vars/all.yml` | Allow Harbor insecure registry |

> See `roles/nomad/defaults/main.yml` and environment-specific `group_vars` for full parameters.

### Template Highlights

**Server (`nomad_server_config.hcl.j2`)**
- Enables `server {}` while disabling client mode.
- `server_join.retry_join` is generated from `NOMAD_SERVER` IPs.
- `consul.token` pulls from environment/secrets to integrate ACL.
- UI, ACL, telemetry enabled by default.

**Client (`nomad_client_config.hcl.j2`)**
- Enables `client {}`, sets `servers`, configures CNI paths and reserved resources.
- Creates host volumes for CSI and workloads (`volumes/shared`, `volumes/minio`).
- Ships with Envoy sidecar image `envoyproxy/envoy:v1.31.8` for Consul Connect.

## Post-Deployment Verification

```bash
# Server health (run on a server node)
nomad server members
nomad status
curl http://localhost:4646/v1/status/leader

# Client registration and resources
nomad node status
nomad node status <node-id>

# Consul service health
consul catalog services
consul catalog nodes -service=nomad
```

If ACLs are enforced, use the management token produced by `nomad acl bootstrap` or the tokens written by `init_cluster.yml` (stored in `ard/token/cloud-native/<env>`).

## Troubleshooting

| Symptom | Possible Cause | Resolution |
|---------|----------------|------------|
| No server leader elected | Missing ACL token, gossip ports blocked | Re-sync tokens from Secrets Manager; ensure ports 4647/4648 are open |
| Client not registering | CNI missing, Docker down, ACL denied | Check `/opt/cni/bin`, `systemctl status docker`, and `journalctl -u nomad` |
| Jobs fail to run | Host volumes missing, insufficient resources | Verify `/opt/nomad/volumes/*` permissions and disk; adjust `nomad_client_reserved_*` |
| Consul integration fails | Wrong token or Connect disabled | Validate `nomad_consul_token`, Consul intentions, and connect configs |
| CNI bridge errors | Kernel modules not loaded | Ensure `bridge` and `br_netfilter` modules are loaded and persisted in `/etc/modules-load.d` |

Use `--tags docker`, `--tags cni`, or `--tags nomad_binary` to re-run targeted stages. For a clean reinstall, remove `/opt/nomad` and re-run the playbook.

## Recommended Follow-up
- Run `setup-ansible/sync_tokens.yml` to refresh Nomad/Consul secrets when credentials rotate.
- Define workloads, gateways, and CSI volumes via the Terraform stack in `services-tf/`.
- Instrument client nodes (CPU, memory, disk, Docker/Containerd health) and collect logs for reliable operations.

## References
- `setup-ansible/roles/nomad/` – defaults, tasks, templates.
- `setup-ansible/README.md` – control-plane deployment overview.
- HashiCorp documentation: [Nomad](https://developer.hashicorp.com/nomad/docs), [Consul Connect](https://developer.hashicorp.com/consul/docs/connect).
