# Consul Cluster Deployment Guide

The Ansible playbooks `consul_server.yml` and `consul_agent.yml` use the `consul` role to provision HashiCorp Consul control-plane and data-plane nodes with ACL, Connect, and DNS integration. This guide highlights the workflow, key variables, validation steps, and troubleshooting tips so you can bring the service mesh online quickly.

## Prerequisites
- Target hosts run CentOS/RHEL 8+ (or compatible) and are reachable over SSH with root/sudo privileges.
- Run `setup-ansible/init_cluster.yml` beforehand to bootstrap ACLs and store management tokens in `ard/token/cloud-native/<env>`.
- Inventory groups should include:
  - `CONSUL_SERVER`: Consul server nodes (≥3 hosts recommended for Raft quorum)
  - `CONSUL_CLIENT`: Consul agent/Envoy nodes
- Open required ports (TCP/UDP 8300, 8301, 8302, 8500, 8600, 19000, etc.).
- Define environment-specific ACL tokens, retry join addresses, DNS recursors in `group_vars/<env>.yml` or `host_vars`.

## Quick Start

```bash
# Deploy Consul servers
ansible-playbook -i dev.ini consul_server.yml \
  -e "target_env=dev"

# Deploy Consul agents + Envoy
ansible-playbook -i dev.ini consul_agent.yml \
  -e "target_env=dev"
```

Useful extra-vars:
- `target_env`: Controls Secrets naming and reporting (default `dev`).
- `consul_node_type`: Override to `server` or `agent` if needed (playbooks set it automatically).
- `skip_dnsmasq`: Set on specific hosts if you do not want dnsmasq/network-manager integration.

## Workflow Overview

### Server Nodes
1. **Validation** – Confirm `consul_node_type="server"`, network facts exist, `CONSUL_SERVER` group defined.
2. **Dependencies** – Install `unzip`, `curl`, `jq`, `ca-certificates`, `bind-utils`, etc.
3. **User & Directories** – Create `consul:consul`, `/etc/consul.d`, `/opt/consul/server_<host>`, `/var/log/consul`.
4. **Binary Install** – Download Consul (default 1.20.6) into `/usr/local/bin`; upgrade if version mismatch.
5. **Configuration Rendering**:
   - `consul_config.json`: datacenter, ACL, Connect, retry join, ports, etc.
   - `consul.service`: systemd unit running `consul agent -server ...`.
6. **Service Startup & Validation** – Start via systemd, wait for port 8500, poll `/v1/status/leader` for Raft leader.

### Agent Nodes
1. **Validation** – Ensure `CONSUL_SERVER` group exists and retry join list is accessible.
2. **Dependencies** – Install `unzip`, `curl`, `jq`, `ca-certificates`, `dnsmasq`, etc.
3. **User & Directories** – Create `consul:consul`, `/opt/consul/agent_<host>`, `/etc/consul.d`.
4. **Binary & Config** – Same as server but with `server=false`, `recursors`, `enable_script_checks`, host-specific node name.
5. **systemd Service** – `consul agent -config-dir=/etc/consul.d`, wait for port 8500.
6. **DNS/Network Integration** (post tasks in `consul_agent.yml`):
   - `network_manager`: Update NetworkManager profile to route `.consul` queries to localhost.
   - `dnsmasq_consul`: Configure dnsmasq to forward `.consul` to 127.0.0.1:8600 while preserving upstream recursors.

## Key Variables

| Category | Variable | Default Source | Description |
|----------|----------|----------------|-------------|
| Version | `consul_version` | `group_vars/all.yml` | Consul release (1.20.6) |
| Network | `consul_bind_address` | `group_vars/all.yml` | Bind address (defaults to `ansible_default_ipv4.address`) |
| Network | `consul_client_address` | same | HTTP/GRPC listen address (`0.0.0.0` by default) |
| ACL | `consul_acl_enabled`, `consul_acl_default_policy` | same | ACL enabled with default policy `deny` |
| Connect | `consul_connect_enabled` | same | Enables Consul Connect |
| Ports | `consul_server_dns_port`, `consul_server_http_port`, `consul_server_grpc_port` | role vars | 8600/8500/8502 |
| Agent | `consul_agent_recursors` | `group_vars/all.yml` or env-specific | DNS upstream recursors for agents |
| Data | `consul_data_dir_base` | `group_vars/all.yml` | Base data path (`/opt/consul`) |
| Tokens | `consul_tokens`, `consul_acls` | `group_vars/<env>.yml` | Bootstrap/agent tokens per environment |

> Refer to `roles/consul/defaults/main.yml` and environment `group_vars` for the complete list.

### `consul_config.json` Highlights
- `retry_join` enumerates all hosts in `CONSUL_SERVER`.
- Server nodes automatically set `bootstrap_expect = len(CONSUL_SERVER)`.
- Agent nodes enable `recursors` and `enable_script_checks`.
- ACL/Connect settings follow the configured defaults; override tokens via variables as needed.

### systemd Service (`consul.service.j2`)
- Runs as the `consul` system user, with an empty `CONSUL_HTTP_TOKEN` placeholder (inject via config or env).
- `ExecStart` differs for servers vs agents (adds `-server` and specific data-dir for servers).
- `LimitNOFILE=65536` to handle high connection volume.

## Post-Deployment Validation

```bash
# Server cluster health
consul members
consul operator raft list-peers
curl http://127.0.0.1:8500/v1/status/leader

# Agent registration and catalog
consul members
consul catalog services

# DNS verification (agent)
dig @127.0.0.1 -p 8600 consul.service.consul
dig @127.0.0.1 service-name.service.consul
```

If ACLs are enforced, use tokens output by `init_cluster.yml` (stored in Secrets Manager) or run `consul login` with the management token.

## Troubleshooting

| Symptom | Possible Cause | Resolution |
|---------|----------------|------------|
| No server leader | Missing ACL token, ports 8300/8301 blocked | Re-sync tokens from Secrets Manager, open firewall, restart service |
| Agent fails to join | Incorrect retry join list, ACL denied | Verify `CONSUL_SERVER` IPs, ensure agent token is valid |
| DNS lookups fail | dnsmasq inactive or resolv.conf not updated | Check `network_manager` role output, `systemctl status dnsmasq` |
| Consul service down | Config validation failed | Run `consul validate /etc/consul.d/consul_config.json`, inspect `/var/log/consul` |
| Connect/Envoy errors | Connect CA not initialized, token mismatch | Confirm `init_cluster.yml` finished, validate Connect policies and tokens |

Diagnostic commands:

```bash
systemctl status consul
journalctl -u consul -f
/usr/local/bin/consul validate /etc/consul.d/consul_config.json
```

## Recommended Follow-up
- Execute `setup-ansible/sync_tokens.yml` periodically to refresh Consul/Nomad/Harbor secrets.
- Manage services, intentions, KV, and jobs declaratively with the Terraform stack (`services-tf/`).
- Add monitoring/alerting (Prometheus, Grafana, Alertmanager) to track Raft health, ACL denials, resource usage.
- For TLS or gossip encryption, extend `consul_config.json.j2` / `consul.service.j2` and store certificates securely.

## References
- `setup-ansible/roles/consul/` – role defaults, tasks, templates.
- `setup-ansible/README.md` – control-plane deployment overview.
- HashiCorp documentation: [Consul Docs](https://developer.hashicorp.com/consul/docs), [Service Mesh](https://developer.hashicorp.com/consul/docs/connect).
