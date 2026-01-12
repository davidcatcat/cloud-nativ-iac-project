# init_server Role 指南

`init_server` 是控制平面初始化的核心角色，專責完成 Consul 與 Nomad 的 ACL bootstrap、預設策略配置、命名空間建立，以及將所有敏感憑證集中上傳至 AWS Secrets Manager。此文件補充 `setup-ansible/README.md` 中的概覽，提供更細部的操作說明與輸入輸出參考。

## 角色摘要
- 何時使用：第一次佈署 Consul / Nomad 叢集，或需要重新 bootstrap 並回填 Secrets Manager 時。
- 涵蓋範圍：ACL bootstrap、Policies/Role 綁定、Nomad namespaces、Consul 服務網格基礎設定、Harbor/MinIO 憑證蒐集。
- 可重複執行：具備冪等性，可用於定期檢查或重新同步憑證；已完成的步驟會自動略過。
- 輸出產物：AWS Secrets Manager 中的 `ard/token/cloud-native/<env>`、`ard/token/harbor/<env>`、`ard/token/minio/<env>` 等條目，以及執行摘要報告。

## 任務流程
1. 驗證輸入參數與 AWS 認證，建立執行前檢查報告。
2. 檢查 Consul / Nomad 服務狀態與既有 ACL bootstrap 狀態。
3. 在尚未 bootstrap 時執行 ACL bootstrap，並建立必要的 Policies / Roles。
4. 建立或確認 Nomad namespaces（預設為 `services` 與 `consul-gateway`），同步預設整合策略。
5. 佈署 Consul 服務網格基礎設定（意圖、ACL Policy、Service Defaults 等）。
6. （可選）透過 Harbor / MinIO 子角色取得密碼或 Access Key，與 Consul/Nomad tokens 一併上傳至 Secrets Manager。
7. 產生執行報告並回傳摘要（預設記錄於 `init_report.j2` 範本）。

## 前置需求
- 目標節點已完成 Consul、Nomad、Harbor、MinIO 等基礎安裝（可依據其他 Playbook 先行佈署）。
- 擁有至目標節點的 SSH 金鑰（預設 `~/.ssh/DEV-ROOT-OPENSSH`）與 Vault 密碼檔 `vault_pass.txt`。
- AWS IAM 認證需具備讀寫 Secrets Manager 權限；若使用臨時憑證，請確保執行期間有效。
- 建議先執行 `ansible-playbook -i <inventory> init_cluster.yml --check` 以確認變更範圍。

## 主要檔案
```
setup-ansible/
├── init_cluster.yml              # 呼叫 init_server 與相關角色的 Playbook
├── group_vars/
│   └── init_server.yml           # 角色預設與環境特定變數
└── roles/
    ├── init_server/
    │   ├── tasks/main.yml        # 主流程，依序 include 子任務
    │   ├── tasks/check_acl.yml   # ACL 狀態檢查
    │   ├── tasks/bootstrap_acl.yml
    │   ├── tasks/nomad_namespaces.yml
    │   ├── tasks/consul_configs.yml
    │   ├── tasks/collect_credentials.yml
    │   ├── templates/init_report.j2
    │   └── defaults/main.yml     # 可覆寫參數
    ├── aws_secrets/              # Secrets Manager 共用流程
    ├── harbor/                   # Harbor 憑證蒐集與同步
    └── minio/                    # MinIO 憑證蒐集與同步
```

## 常用執行方式
```bash
# DEV 環境完整初始化
ansible-playbook -i dev.ini init_cluster.yml \
  -e "environment=dev" \
  -e "aws_access_key_id=..." \
  -e "aws_secret_access_key=..."

# SIT 環境
ansible-playbook -i sit.ini init_cluster.yml -e "environment=sit"

# 本地測試：略過 Secrets Manager 寫入
ansible-playbook -i dev.ini init_cluster.yml -e "skip_aws_upload=true"

# 啟用更詳細輸出
ansible-playbook -i dev.ini init_cluster.yml -e "debug_mode=true" -vvv
```
- 支援乾跑模式 `--check`；會執行狀態檢查但不異動遠端系統。
- 若 AWS 認證已透過環境變數或 IAM Role 提供，可省略 `aws_access_key_id` / `aws_secret_access_key`。
- 適用多環境（`dev`、`sit`、`f1`~`f8`），請確認對應的 inventory 與 group_vars 已配置。

## 參數與可覆寫變數
- `environment`：執行目標環境；影響 Secrets 命名、Policies 與命名空間。
- `aws_access_key_id`、`aws_secret_access_key`：AWS 認證；若使用 IAM Role 可省略。
- `skip_aws_upload` (預設 `false`)：為 `true` 時僅在本機顯示憑證，不上傳 Secrets。
- `debug_mode` (預設 `false`)：增加除錯輸出並保留部分中間結果。
- 其他參數可於 `group_vars/init_server.yml` 或 `roles/init_server/defaults/main.yml` 中調整，例如 ACL Policy 模板、Nomad namespace 清單等。

## Secrets 上傳結果
角色執行完畢後，預期會建立 / 更新下列 Secrets（以 `dev` 為例）：
- `ard/token/cloud-native/dev`
  ```json
  {
    "consul": {
      "bootstrap_token": "...",
      "client_agent_token": "...",
      "client_default_token": "...",
      "server_agent_token": "...",
      "server_default_token": "...",
      "nomad_integration_token": "..."
    },
    "nomad": {
      "bootstrap_token": "...",
      "gateway_token": "..."
    },
    "metadata": {
      "environment": "dev",
      "generated_at": "2024-01-01T00:00:00Z",
      "server": "10.80.0.46"
    }
  }
  ```
- `ard/token/harbor/dev`：包含 Harbor 管理員密碼、Robot 帳號與資料庫密碼。
- `ard/token/minio/dev`：包含 MinIO API / Console 端點、Access/Secret key 及 metadata。

若設定 `skip_aws_upload=true`，上述內容會僅在執行輸出中顯示，不會寫入 Secrets Manager。

## 驗證與後續作業
1. 登入任一 Consul Server，驗證叢集與 ACL 狀態：
   ```bash
   consul members
   consul operator raft list-peers
   consul acl token read -self
   ```
2. 驗證 Nomad 狀態與 namespaces：
   ```bash
   nomad server members
   nomad namespace status
   ```
3. 透過 `aws secretsmanager get-secret-value` 檢查 Secrets 是否更新。
4. 若後續要部署服務，請轉往 `services-tf/` 依據新的憑證執行 Terraform。

## 故障排除
- **ACL 已完成 bootstrap**：屬正常情況，角色會偵測到並自動跳過。
- **AWS 認證失敗**：確認憑證是否有效並具備 Secrets Manager 權限。
- **服務無法連線**：檢查 8500 / 4646 等必要連線是否開放，並確認 Consul / Nomad systemd 服務狀態。
- **Namespace 建立失敗**：確認 Nomad Bootstrap token 是否仍有效，必要時重置 `skip_nomad_namespace` 相關變數重新執行。
- 啟用 `debug_mode=true -vvv` 可獲得詳細任務輸出，方便定位問題。

## 參考資源
- `setup-ansible/README.md`：控制平面整體操作指南。
- `roles/init_server/defaults/main.yml`：可覆寫變數與預設值。
- `roles/aws_secrets/tasks/main.yml`：Secrets Manager 寫入流程。
- `services-tf/README.md`：完成初始化後的 Terraform 服務佈署流程。
