# Harbor 映像倉庫部署指南

`harbor_install.yml` 透過 Ansible 自動化部署 Harbor v2.13.2（離線安裝包），同時初始化 Robot 帳號與憑證並同步至 AWS Secrets Manager。本指南整理流程、重要設定與常見問題，協助快速完成 registry 環境建置。

## 前置需求
- 目標主機為 CentOS/RHEL 8+ 或相容系統，可透過 SSH 以 root/sudo 帳號存取。
- 確保磁碟剩餘空間 ≥ 40GB，並預留 `/data`、`/var/log/harbor` 等目錄空間。
- 已開放 HTTP/HTTPS（80/443）與 Docker Daemon 相關埠號。
- 如果使用公司內部 proxy / 防火牆，需允許下載 Docker CE 與 Harbor 離線套件。
- 建議先透過 `setup-ansible/init_cluster.yml` 完成 Secrets Manager 初始化，以接收 Harbor 憑證。

## 快速開始

```bash
ansible-playbook -i dev.ini harbor_install.yml \
  -e "harbor_hostname=registry.dev.example.com" \
  -e "aws_access_key_id=..." \
  -e "aws_secret_access_key=..." \
  -e "target_env=dev"
```

常用參數：
- `harbor_hostname`：Harbor Domain 或 IP（預設為 `ansible_default_ipv4.address`）。
- `harbor_force_network_cleanup`：預設 `true`，於部署前清理舊 Docker 網路。
- `harbor_admin_password` / `harbor_db_password`：建議以 Ansible Vault 加密後覆寫。
- `skip_aws_upload`：測試環境可設為 `true`，避免寫入正式 Secrets。

## 部署流程摘要

1. **系統準備**
   - （可選）更新系統套件、建立 `/data`、`/var/log/harbor`、`/opt` 等目錄。
   - 檢查是否已有 Harbor 安裝。
2. **參數與環境驗證**
   - 確認 inventory 中存在 `DOCKER_HUB` 群組且可連線。
   - 檢查網路介面、磁碟空間、必要權限。
3. **Docker 安裝與設定**
   - 安裝 dnf plugins、加入 Docker CE repo。
   - 安裝 Docker CE、Buildx、Compose plugin。
   - 渲染 `/etc/docker/daemon.json`（含 insecure registry、log driver 等設定）。
   - 啟動並設定 Docker 開機自動執行。
4. **（可選）Docker 網路清理**
   - 停止 Docker，執行 `docker system prune`/`docker network prune`。
   - 重新啟動 Docker 並等待 daemon 就緒。
5. **Harbor 安裝包處理**
   - 建立 `/opt/harbor`。
   - 若未存在，下載 Harbor 離線包（`harbor-offline-installer-v2.13.2.tgz`）。
   - 解壓後生成 `harbor.yml` 模板。
6. **Harbor 配置與安裝**
   - 套用自訂變數（Hostname、TLS、Trivy、ChartMuseum、Robot 帳號）。
   - 執行 `prepare` 與 `install.sh`。
   - 監控安裝輸出並重試（最多 `harbor_max_install_retries` 次）。
7. **驗證與摘要**
   - 等待 Harbor 服務穩定，檢查容器狀態。
  - 使用 `/api/v2.0/systeminfo` 驗證 API。
   - 顯示管理者登入資訊、Docker 登入指令、Robot 帳號等摘要。
8. **憑證收集與 Secrets 上傳**
   - 收集 Harbor Admin/DB/Robot 帳密與 Endpoint。
   - 呼叫 `aws_secrets` role 寫入 `ard/token/harbor/<env>`。

## 主要設定參數

| 類別 | 變數 | 預設值 | 說明 |
|------|------|--------|------|
| 版本 | `harbor_version` | `2.13.2` | 部署的 Harbor 版本 |
| 下載 | `harbor_download_url` | 官方 GitHub 離線包 | 可改為內部鏡像 |
| 網路 | `harbor_hostname` | 目標主機 IP | 設為正式域名以支援 TLS |
| 網路 | `harbor_http_port` / `harbor_https_port` | 80 / 443 | 可依需求調整 |
| 認證 | `harbor_admin_password` | `Harbor12345` | 管理者密碼，建議 Vault |
| 認證 | `harbor_robot_account_name` | `nomad-robot` | 自動建立的 Robot 帳號 |
| 組件 | `harbor_with_trivy` | `true` | 啟用 Trivy 漏掃 |
| 組件 | `harbor_with_chartmuseum` | `true` | 啟用 Helm Chart 倉庫 |
| 儲存 | `harbor_data_volume` | `/data` | Harbor 資料掛載點 |

> 完整變數請參考 `roles/harbor/defaults/main.yml` 與各環境 `group_vars`。

### `harbor.yml` 模板重點
- `hostname`：對外網址（HTTP/HTTPS）。
- `harbor_admin_password`：管理者密碼。
- `database.password`、`data_volume`：資料庫與檔案儲存設定。
- `external_database` / `external_redis`：如需使用外部服務可覆寫。
- `trivy`、`chartmuseum`、`notary` 等子區塊控制各組件。
- Robot 帳號與 Webhook 會由角色自動建立並同步至 Secrets Manager。

## 部署後驗證

```bash
# Docker 容器狀態
docker ps --filter name=harbor

# Harbor API 健康檢查
curl http://<hostname>:<port>/api/v2.0/systeminfo

# Docker 客戶端登入與測試推送
docker login <hostname>:<port>
docker pull hello-world
docker tag hello-world <hostname>:<port>/library/hello-world:latest
docker push <hostname>:<port>/library/hello-world:latest
```

AWS Secrets（`ard/token/harbor/<env>`）範例：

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

## 故障排除

| 問題 | 可能原因 | 解法 |
|------|----------|------|
| Docker 服務無法啟動 | 套件衝突、舊 network | 啟用 `harbor_force_network_cleanup`、檢查 `/etc/docker/daemon.json` |
| 安裝腳本失敗 | 磁碟空間不足、權限問題 | 檢查 `/var/log/harbor`、重試 `./install.sh`，確保 `/data` 可寫 |
| 80/443 埠被占用 | Nginx / httpd 已啟動 | 停用既有服務或改用自訂埠 |
| Trivy 更新失敗 | Proxy / DNS 問題 | 設定 `HTTP_PROXY`、檢查 `/var/log/harbor/trivy.log` |
| Robot 帳號未建立 | API 執行失敗或 token 過期 | 檢查 `roles/harbor/tasks/robot_account.yml` 日誌，可用 `harbor robot list` 驗證 |

常用診斷指令：

```bash
# Harbor docker-compose 日誌
docker-compose -f /opt/harbor/docker-compose.yml logs --tail 100

# 單一服務日誌
docker logs harbor-core
docker logs harbor-portal

# 檢查憑證同步結果
aws secretsmanager get-secret-value --secret-id ard/token/harbor/dev
```

## 後續操作建議
- 定期執行 `setup-ansible/sync_tokens.yml` 輪換 Robot 帳號與同步 Secrets。
- 透過 `services-tf/` 將 Harbor Robot 憑證提供給 Nomad Job（例如私有映像拉取）。
- 若要啟用 HTTPS，請預先準備 TLS 憑證並覆寫 `harbor_https_cert_path` / `harbor_https_key_path`。
- 建議整合監控（Prometheus、Grafana）與告警，監控 Harbor 容器狀態與儲存容量。
