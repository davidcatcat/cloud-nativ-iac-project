# Setup Ansible 控制平面指南

此目錄提供 Consul、Nomad、Harbor、MinIO 等核心元件的 Ansible Playbook 與共用角色，協助快速建置與維運雲原生控制平面，同時處理 ACL bootstrap、Secrets 蒐集與多環境設定。

## 核心能力
- 多叢集部署：涵蓋 Consul / Nomad Server 與 Client、Harbor、MinIO 等 Playbook。
- 初始作業自動化：`init_cluster.yml` 一次完成 ACL bootstrap、Nomad namespaces 建立與預設策略部署。
- 憑證集中化：共用 `roles/aws_secrets` 將 Consul / Nomad / Harbor / MinIO 認證寫入 AWS Secrets Manager。
- 本地驗證支援：結合根目錄 `docker-compose.yml` 可在本地快速模擬多節點環境。

## 目錄結構
```
setup-ansible/
├── ansible.cfg              # 目錄預設設定 (SSH、Python、Vault 等)
├── init_cluster.yml         # 控制平面初始化主流程
├── consul_{server,agent}.yml# Consul Server / Agent + Envoy 部署
├── nomad_{server,client}.yml# Nomad 叢集與應用節點部署
├── harbor_install.yml       # Harbor 安裝與 Robot 帳號建立
├── minio_cluster.yml        # MinIO 叢集部署與憑證同步
├── sync_tokens.yml          # 重新整理 Secrets Manager 中的憑證
├── group_vars/, host_vars/  # 分層變數 (環境/角色/主機)
├── roles/                   # 角色集合 (consul, nomad, harbor, minio, init_server…)
├── templates/               # 共用設定範本
└── dev.ini, sit.ini, local.ini, prod.ini.example # 各環境 inventory
```

## 前置需求
- Python 3.9 以上與 Ansible 2.14+，建議於虛擬環境中執行 (`python -m venv .venv`)。
- 具備至目標節點的 SSH 金鑰，預設為 `~/.ssh/DEV-ROOT-OPENSSH`。
- `setup-ansible/vault_pass.txt`：供 Ansible Vault 讀取敏感變數。
- AWS Access Key / Secret (必要時透過變數或環境變數提供)。
- 欲在本地測試，需安裝 Docker 與 Docker Compose 並先建立 `my-centos` 基底映像。

## 快速開始

### 1. 控制平面初始化
```bash
cd setup-ansible

# 乾跑檢查
ansible-playbook -i dev.ini init_cluster.yml --check

# 實際部署 (示範 dev 環境)
ansible-playbook -i dev.ini init_cluster.yml \
  -e "environment=dev" \
  -e "aws_access_key_id=..." \
  -e "aws_secret_access_key=..."
```
- Playbook 會檢查 Consul / Nomad 服務狀態、執行 ACL bootstrap、建立 `services` 與 `consul-gateway` namespaces，並將 tokens 上傳至 `ard/token/cloud-native/<env>`。
- 若只想驗證流程，可加入 `-e "skip_aws_upload=true"`，避免寫入正式 Secrets。

### 2. 例行維運常見作業
- 更新 Consul Server：`ansible-playbook -i dev.ini consul_server.yml`
- 安裝 Consul Agent + Envoy 至應用節點：`ansible-playbook -i dev.ini consul_agent.yml`
- 部署 Nomad Server / Client：`ansible-playbook -i dev.ini nomad_server.yml`、`nomad_client.yml`
- 安裝 Harbor 並發行 Robot 帳號：`ansible-playbook -i dev.ini harbor_install.yml`
- 部署 MinIO 叢集：`ansible-playbook -i dev.ini minio_cluster.yml`
- 重送 Secrets 至 AWS：`ansible-playbook -i dev.ini sync_tokens.yml`

## Playbook 對照表
- `init_cluster.yml`：初始化完整環境，包含 ACL bootstrap、Consul/Nomad 策略與 Secrets 上傳。
- `consul_server.yml` / `consul_agent.yml`：控制平面與數據平面部署，可用 `--tags consul`、`--tags envoy` 分段執行。
- `nomad_server.yml` / `nomad_client.yml`：Nomad 叢集與應用節點安裝與升級。
- `harbor_install.yml`：Harbor 套件安裝、Robot 帳號建立、憑證同步至 `ard/token/harbor/<env>`。
- `minio_cluster.yml`：建置 MinIO 與憑證擷取，寫入 `ard/token/minio/<env>`。
- `sync_tokens.yml`：無侵入重新擷取既有 tokens，適用於憑證遺失或輪換。
- `templates/`：包含 systemd unit 與各類設定範本，可搭配角色覆寫。

## 變數與憑證管理
- 變數優先序：`host_vars/{{ inventory_hostname }}` > `group_vars/<env>.yml` > `group_vars/all.yml` > `roles/*/vars` > `roles/*/defaults`。
- 機密值採 Ansible Vault 加密，可使用 `ansible-vault edit group_vars/dev.yml` 調整。
- Secrets Manager 命名：
  - `ard/token/cloud-native/<env>`：Consul / Nomad tokens、metadata、整合用 credentials。
  - `ard/token/harbor/<env>`：Harbor 管理員密碼、Robot 帳號、資料庫密碼。
  - `ard/token/minio/<env>`：MinIO API / Console 端點與 access/secret key。
- `skip_aws_upload` 參數可在測試時避免寫入 Secrets Manager。

## 驗證與疑難排解
- `--check`：乾跑模式，確認變更內容。
- `-vvv`：提升輸出層級以除錯 SSH 或模組問題。
- `ansible-playbook --syntax-check PLAYBOOK`：快速檢查語法。
- 常見檢查指令：
  - Consul：`consul members`、`consul operator raft list-peers`
  - Nomad：`nomad server members`、`nomad node status`
  - Harbor：登入 `/harbor/api/v2.0/health` 確認健康狀態
  - MinIO：`mc admin info` / 透過 Console 驗證

## 相關文件
- 根目錄 `README.md`：整體 IaC 架構與工作流程說明。
- `README_init_server.md`：初始化角色 (`init_server`) 詳細任務與 Secrets 結構。
- `claudedocs/*.md`：Harbor / Nomad 深入安裝操作手冊。
- `services-tf/README.md`：Terraform 服務層宣告流程與配置格式。
