# MinIO Cluster Deployment Guide

## Command Execution

```bash
ansible-playbook -i [inventory_file] minio_cluster.yml \
  -e "aws_access_key_id=..." \
  -e "aws_secret_access_key=..." \
  -e "target_env=dev"
```

## Detailed Steps

### 1. Parameter Validation Phase
- Ensure `aws_access_key_id` / `aws_secret_access_key` are provided (the playbook stops immediately if missing).
- Verify `target_env` and the `MINIO_CLUSTER` host group exist in the inventory.

### 2. User and Directory Provisioning Phase
- Create the MinIO system user and group (default `minio:minio`, UID/GID 1001).
- Create required directories with `0755` permissions:
  - Data directory: `/data/minio`
  - Configuration directory: `/etc/minio`
  - Log directory: `/var/log/minio`
  - PID directory: `/var/run/minio`

### 3. Binary Installation Phase
- Download the requested version (default `RELEASE.2025-07-23T15-54-02Z`) from the official MinIO archive.
- Install to `/usr/local/bin/minio` with executable permissions.
- Run `minio --version` to log the installed version.

### 4. Environment & systemd Configuration Phase
- Render `/etc/minio/minio.env` from `minio.env.j2` with credentials, Prometheus, compression, and other settings.
- Render `/etc/systemd/system/minio.service` to enable cluster-aware startup and auto-restart.
- When cluster mode is enabled, generate the endpoint list for all nodes (used in `ExecStart`).

### 5. Service Startup Phase
- Reload systemd and start the `minio` service (enabled on boot).
- Wait for API port 9000 and Console port 9001 to become reachable.
- Call `/minio/health/live` to confirm service health.

### 6. Credential Collection & Secret Upload Phase
- Build the API / Console URLs plus root credentials per node.
- Assemble the Secrets payload with metadata (`environment`, `generated_at`, `server`).
- Invoke the shared `aws_secrets` role to persist secrets to `ard/token/minio/<env>`.

### 7. Post-run Summary
- After the post tasks, the playbook prints:
  - Cluster node count
  - API / Console URLs for each node
  - Root username / password
- Use the summary for handover or verification records.

---

# Key Configuration Files

## MinIO Environment File (`minio.env.j2`)

| Variable | Description | Default | How to override |
|----------|-------------|---------|-----------------|
| `MINIO_ROOT_USER` | Admin username | `minioadmin` | Override `minio_root_user` |
| `MINIO_ROOT_PASSWORD` | Admin password | `minioadmin123` | Override `minio_root_password` (encrypt via Vault) |
| `MINIO_BIND_ADDRESS` | Bind address | Injected via `ExecStart` | Override `minio_bind_address` |
| `MINIO_PROMETHEUS_AUTH_TYPE` | Prometheus auth mode | `public` | Change to `jwt` / `iam` if needed |
| `MINIO_COMPRESS*` | Compression settings | Enabled for common extensions/MIME | Override related variables |

## systemd Service File (`minio.service.j2`)

| Parameter | Source Variable | Purpose |
|-----------|-----------------|---------|
| `User` / `Group` | `minio_user` / `minio_group` | Runtime identity |
| `ExecStart` | `minio_binary_path`, `minio_data_dir`, cluster endpoints | Controls single vs cluster start command |
| `EnvironmentFile` | `minio_env_file` | Points to the rendered env file |
| `Restart`, `LimitNOFILE` | Template defaults | Provide auto-restart and FD limits |

## AWS Secrets Output (sample)

```json
{
  "endpoint": "http://10.80.0.50:9000",
  "console": "http://10.80.0.50:9001",
  "root_user": "minioadmin",
  "root_password": "********",
  "access_key": "minioadmin",
  "secret_key": "********",
  "metadata": {
    "environment": "dev",
    "generated_at": "2024-07-12T09:30:15Z",
    "server": "10.80.0.50"
  }
}
```

---

# Troubleshooting

## Service does not start / API not reachable
- Inspect `systemctl status minio` and `/var/log/minio/minio.log` for errors.
- Ensure ports 9000 / 9001 are not blocked by firewalls or occupied by other services.
- Verify `/etc/minio/minio.env` contains valid ASCII characters and correct credentials.

## AWS credential failure
- The playbook asserts `aws_access_key_id` / `aws_secret_access_key` at the beginning.
- Confirm the IAM principal has `secretsmanager:CreateSecret` and `PutSecretValue` permissions.

## Data directory located on root disk
```
drive is part of root drive, will not be used, please investigate - drive will be offline (*fmt.wrapError)
```

MinIO refuses to use the root disk to avoid filling up the OS partition.

**Resolution options:**
1. Mount a dedicated disk or logical volume, e.g.:
   ```bash
   mkfs.xfs /dev/nvme1n1
   mkdir -p /data/minio
   echo '/dev/nvme1n1 /data/minio xfs defaults 0 0' >> /etc/fstab
   mount -a
   ```
   Ensure `minio_data_dir` points to the mounted path.
2. For non-production labs only, extend the environment file to include `MINIO_SKIP_ROOT_DISK_CHECK=yes` (by overriding the template or adding an extra env block). Document the risk clearly and avoid in production.
3. Use `lsblk -f` or `findmnt /data/minio` before provisioning to confirm the data path is backed by a dedicated device.

## Cluster nodes cannot connect
- Cluster mode builds endpoints like `http://<host>:9000/data/minio`; verify mutual network and DNS reachability.
- Ensure every node uses the same directory structure and permissions.

---

# Suggested Follow-up Actions
- Run `setup-ansible/sync_tokens.yml` if credentials change and need to be re-uploaded to Secrets Manager.
- Terraform workloads can read `ard/token/minio/<env>` via `aws_secretsmanager_secret_version`.
- Enable monitoring/alerting using the exposed Prometheus metrics (`MINIO_PROMETHEUS_AUTH_TYPE=public`) to track capacity and health.
