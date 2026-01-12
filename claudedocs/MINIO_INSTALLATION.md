# MinIO 叢集部署步驟

## 執行命令

```bash
ansible-playbook -i [inventory_file] minio_cluster.yml \
  -e "aws_access_key_id=..." \
  -e "aws_secret_access_key=..." \
  -e "target_env=dev"
```

## 詳細步驟

### 1. 參數驗證階段
- 確認 `aws_access_key_id` / `aws_secret_access_key` 變數已提供（缺少時會直接終止）。
- 確認 `target_env` 與 `MINIO_CLUSTER` 主機群組已在 inventory 定義。

### 2. 使用者與目錄建立階段
- 建立 MinIO 系統使用者與群組（預設 `minio:minio`，UID/GID 1001）。
- 建立所需目錄：
  - 資料目錄：`/data/minio`
  - 設定目錄：`/etc/minio`
  - 日誌目錄：`/var/log/minio`
  - PID 目錄：`/var/run/minio`
- 為上述目錄設定 `0755` 權限與 MinIO 擁有者。

### 3. 二進位檔安裝階段
- 從官方來源下載對應版本（預設 `RELEASE.2025-07-23T15-54-02Z`）的 MinIO 二進位檔。
- 安裝至 `/usr/local/bin/minio` 並設定 0755 權限。
- 驗證版本資訊並輸出至安裝日誌。

### 4. 環境與 systemd 設定階段
- 以 `minio.env.j2` 生成 `/etc/minio/minio.env`，設定根帳號、密碼、Prometheus/壓縮等參數。
- 產生 systemd 服務檔 `/etc/systemd/system/minio.service`，支援叢集模式與自動啟動。
- （如為叢集）為每個節點建立 Endpoints 清單，用於啟動時自動拼接節點 URL。

### 5. 服務啟動階段
- 重新載入 systemd 並啟用 `minio` 服務。
- 等待 API (9000) 與 Console (9001) 連線可用。
- 呼叫 `/minio/health/live` API 確認健康狀態。

### 6. 憑證蒐集與回傳階段
- 依節點 IP 建立 MinIO API / Console URL、Root 帳密與 Access/Secret Key。
- 組合成 Secrets Payload，包含 `environment`、`generated_at`、`server` 等 metadata。
- 呼叫共用 `aws_secrets` Role 將資訊寫入 `ard/token/minio/<env>`。

### 7. 執行後摘要
- Playbook 結束後會輸出：
  - 叢集節點總數
  - 每個節點的 API / Console URL
  - Root User / Password
- 適合作為運維交接或驗證紀錄。

---

# 主要配置檔案說明

## MinIO 環境設定檔 (`minio.env.j2`)

| 環境變數 | 說明 | 預設值 | 調整方式 |
|----------|------|--------|----------|
| `MINIO_ROOT_USER` | 管理者帳號 | `minioadmin` | 於 inventory 或 `group_vars` 覆寫 `minio_root_user` |
| `MINIO_ROOT_PASSWORD` | 管理者密碼 | `minioadmin123` | 覆寫 `minio_root_password`，並於 Vault 加密 |
| `MINIO_BIND_ADDRESS` | 綁定位址 | 由 systemd `ExecStart` 參數帶入 | 覆寫 `minio_bind_address` |
| `MINIO_PROMETHEUS_AUTH_TYPE` | Prometheus 驗證方式 | `public` | 依需求改為 `jwt`/`iam` |
| `MINIO_COMPRESS` / `MINIO_COMPRESS_*` | 壓縮設定 | 啟用 PDF/TXT 等常見格式 | 覆寫 `minio_compress_*` 相關變數 |

## systemd 服務檔 (`minio.service.j2`)

| 參數 | 來源變數 | 說明 |
|------|----------|------|
| `User` / `Group` | `minio_user` / `minio_group` | MinIO 執行身份 |
| `ExecStart` | `minio_binary_path`、`minio_data_dir`、叢集 endpoints | 控制是否為單節點或叢集模式 |
| `EnvironmentFile` | `minio_env_file` | 指向生成之環境檔 |
| `Restart` / `LimitNOFILE` | 模板固定 | 提供自動重啟與 FD 限制設定 |

## AWS Secrets 輸出結構（範例）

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

# 故障排除

## MinIO 無法啟動 / API 未開放
- 檢查 `systemctl status minio` 與 `/var/log/minio/minio.log` 中的錯誤資訊。
- 確認 9000 / 9001 端口未被防火牆或其他服務占用。
- 檢查 `/etc/minio/minio.env` 是否存在非 ASCII 字元或破損。

## AWS 認證錯誤
- Playbook 會在最前面檢查 `aws_access_key_id` / `aws_secret_access_key` 是否存在。
- 請確認提供之 IAM 使用者有 `secretsmanager:CreateSecret`、`PutSecretValue` 權限。

## 資料磁碟位於 Root 分割區
```
drive is part of root drive, will not be used, please investigate - drive will be offline (*fmt.wrapError)
```

MinIO 偵測到資料目錄與系統根分割區共用磁碟，為避免填滿系統磁碟，服務會拒絕啟動。

**處理方式：**
1. 建議掛載獨立磁碟或 LVM/RAID Volume，例如：
   ```bash
   mkfs.xfs /dev/nvme1n1
   mkdir -p /data/minio
   echo '/dev/nvme1n1 /data/minio xfs defaults 0 0' >> /etc/fstab
   mount -a
   ```
   確認 `minio_data_dir` 指向此掛載點。
2. 若僅在開發環境測試，可於自訂變數加入 `minio_env_extra`（或覆寫模板）設置 `MINIO_SKIP_ROOT_DISK_CHECK=yes`，但務必標註僅供非正式環境使用。
3. 部署前可透過 `lsblk -f` 或 `findmnt /data/minio` 確認資料路徑對應的裝置是否獨立。

## 叢集節點無法互通
- 叢集模式會使用 `http://<host>:9000/data/minio` 格式拼出多個 endpoint，請確認 MinIO 節點彼此網路與 DNS 可達。
- 需要確保所有節點的 `minio_data_dir` 結構一致。

---

# 建議後續作業
- 完成 MinIO 部署後，透過 `setup-ansible/sync_tokens.yml` 可在憑證變更時重新回寫 Secrets。
- 若需在 Terraform 中引用 MinIO 憑證，可透過 `aws_secretsmanager_secret_version` 讀取 `ard/token/minio/<env>`。
- 叢集節點建議設定監控與告警（Prometheus 指標：`MINIO_PROMETHEUS_AUTH_TYPE=public`），確保容量與健康狀態受監測。
