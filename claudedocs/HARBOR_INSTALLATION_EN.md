# Harbor Registry Deployment Guide

`harbor_install.yml` automates Harbor v2.13.2 (offline installer) rollout, provisions a robot account, and syncs credentials to AWS Secrets Manager. This document summarizes prerequisites, workflow, configuration, and troubleshooting to help you bring up a production-ready registry.

## Prerequisites
- Target hosts run CentOS/RHEL 8+ (or compatible) and are reachable via SSH (root or sudo).
- Ensure ≥40 GB of free disk space and allocate storage for `/data`, `/var/log/harbor`, etc.
- Open HTTP/HTTPS (80/443) and Docker daemon-related ports.
- Allow access to Docker CE repositories and Harbor offline packages through any corporate proxy/firewall.
- Run `setup-ansible/init_cluster.yml` beforehand so Secrets Manager is ready to store Harbor credentials.

## Quick Start

```bash
ansible-playbook -i dev.ini harbor_install.yml \
  -e "harbor_hostname=registry.dev.example.com" \
  -e "aws_access_key_id=..." \
  -e "aws_secret_access_key=..." \
  -e "target_env=dev"
```

Key parameters:
- `harbor_hostname`: Domain or IP used by Harbor (defaults to `ansible_default_ipv4.address`).
- `harbor_force_network_cleanup`: `true` by default; removes legacy Docker networks before install.
- `harbor_admin_password`, `harbor_db_password`: Override via Ansible Vault.
- `skip_aws_upload`: Set to `true` for lab environments to skip Secrets Manager writes.

## Deployment Workflow

1. **System Preparation**
   - Optionally update packages and create `/data`, `/var/log/harbor`, `/opt`.
   - Detect any existing Harbor installation.
2. **Parameter & Environment Validation**
   - Ensure inventory defines group `DOCKER_HUB` and hosts respond.
   - Verify network interfaces, disk space, and permissions.
3. **Docker Provisioning**
   - Install dnf plugins and add Docker CE repository.
   - Install Docker CE, Buildx, Compose plugin.
   - Render `/etc/docker/daemon.json` (insecure registry, log driver, etc.).
   - Enable and start Docker on boot.
4. **(Optional) Docker Network Cleanup**
   - Stop Docker, run `docker system prune` / `docker network prune`.
   - Restart Docker and wait for the daemon to be ready.
5. **Harbor Package Handling**
   - Create `/opt/harbor`.
   - Download `harbor-offline-installer-v2.13.2.tgz` if missing.
   - Extract and generate `harbor.yml` from templates.
6. **Harbor Configuration & Install**
   - Apply hostname, TLS, Trivy, ChartMuseum, robot account options.
   - Run `prepare` and `install.sh`.
   - Monitor output and retry up to `harbor_max_install_retries`.
7. **Verification & Summary**
   - Wait for Harbor services to stabilize and confirm container status.
   - Call `/api/v2.0/systeminfo` to validate API readiness.
   - Print admin login, Docker push workflow, and robot account details.
8. **Credential Collection & Secret Sync**
   - Gather admin/DB/robot credentials and endpoints.
   - Invoke the `aws_secrets` role to write `ard/token/harbor/<env>`.

## Key Variables

| Category | Variable | Default | Description |
|----------|----------|---------|-------------|
| Version | `harbor_version` | `2.13.2` | Harbor release |
| Download | `harbor_download_url` | GitHub offline package | Use internal mirror if needed |
| Network | `harbor_hostname` | Host IP | Set to production domain for TLS |
| Network | `harbor_http_port` / `harbor_https_port` | 80 / 443 | Customize as required |
| Auth | `harbor_admin_password` | `Harbor12345` | Admin password (Vault recommended) |
| Auth | `harbor_robot_account_name` | `nomad-robot` | Auto-generated robot account |
| Components | `harbor_with_trivy` | `true` | Enable Trivy scanning |
| Components | `harbor_with_chartmuseum` | `true` | Enable Helm Chart repository |
| Storage | `harbor_data_volume` | `/data` | Harbor data mount |

> See `roles/harbor/defaults/main.yml` and environment `group_vars` for the full list.

### `harbor.yml` Highlights
- `hostname`: Public URL (HTTP/HTTPS).
- `harbor_admin_password`: Administrator credential.
- `database.password`, `data_volume`: Storage configuration.
- `external_database` / `external_redis`: Override to use external services.
- Component blocks (`trivy`, `chartmuseum`, `notary`, etc.) toggle add-ons.
- Robot account & webhook secrets are generated and stored in Secrets Manager.

## Post-Deployment Validation

```bash
# Running containers
docker ps --filter name=harbor

# Harbor API health
curl http://<hostname>:<port>/api/v2.0/systeminfo

# Docker login & push test
docker login <hostname>:<port>
docker pull hello-world
docker tag hello-world <hostname>:<port>/library/hello-world:latest
docker push <hostname>:<port>/library/hello-world:latest
```

AWS Secrets (`ard/token/harbor/<env>`) sample:

```json
{
  "endpoint": "http://registry.dev.example.com",
  "https_endpoint": "https://registry.dev.example.com",
  "hostname": "registry.dev.example.com",
  "admin": {
    "username": "admin",
    "password": "********"
  },
  "robot": {
    "username": "robot$nomad-robot",
    "password": "********"
  },
  "database": {
    "password": "********"
  },
  "metadata": {
    "environment": "dev",
    "generated_at": "2024-07-12T09:30:15Z",
    "server": "10.80.0.60"
  }
}
```

## Troubleshooting

| Issue | Root Cause | Resolution |
|-------|------------|------------|
| Docker service fails | Package conflicts, stale networks | Enable `harbor_force_network_cleanup`, inspect `/etc/docker/daemon.json` |
| `install.sh` errors | Insufficient disk or permissions | Check `/var/log/harbor`, retry `./install.sh`, ensure `/data` writable |
| Ports 80/443 busy | Existing Nginx/httpd service | Stop conflicting service or configure custom ports |
| Trivy update fails | Proxy/DNS restrictions | Configure proxy (`HTTP_PROXY`), check `/var/log/harbor/trivy.log` |
| Robot account missing | API failure or expired token | Inspect `roles/harbor/tasks/robot_account.yml` logs, verify via `harbor robot list` |

Diagnostic commands:

```bash
# docker-compose logs
docker-compose -f /opt/harbor/docker-compose.yml logs --tail 100

# Individual service logs
docker logs harbor-core
docker logs harbor-portal

# Verify secret sync
aws secretsmanager get-secret-value --secret-id ard/token/harbor/dev
```

## Recommended Follow-up
- Run `setup-ansible/sync_tokens.yml` periodically to rotate robot credentials and refresh Secrets Manager.
- Supply Harbor robot credentials to Nomad jobs via the Terraform stack (`services-tf/`).
- To enable HTTPS, prepare certificates and override `harbor_https_cert_path` / `harbor_https_key_path`.
- Add monitoring (Prometheus/Grafana) and alerting for Harbor container health and storage usage.
