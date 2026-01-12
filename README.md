# Cloud Native IaC 平台

本專案整合 Ansible 與 Terraform，協助建置 Consul / Nomad 服務網格、Harbor 與 MinIO 等雲原生平台組件，並以程式碼化方式管理服務宣告、權限及憑證。透過單一儲存庫即可完成控制平面部署、Secrets 管理與服務治理。

## 核心能力
- 控制平面自動化：以 Ansible 建置 Consul、Nomad、Harbor、MinIO 等叢集，並自動執行 ACL bootstrap、Robot 帳號建立與認證蒐集。
- 服務治理配置：以 Terraform 管理 Nomad Job、Consul Routes、Intentions、KV、External Service 與 CSI Volume，確保環境一致與可追蹤。
- 憑證集中管理：透過共用 Role 將敏感資訊同步至 AWS Secrets Manager，並支援跳過上傳的測試模式。
- 可重複測試環境：提供 Docker Compose 與客製 CentOS 映像，便於在本地驗證服務網格流程。

## 專案結構
```
cloud-native-iac/
├── setup-ansible/              # 控制平面部署與初始化 Playbooks
│   ├── roles/                  # Consul / Nomad / Harbor / MinIO / AWS Secrets 等角色
│   ├── init_cluster.yml        # 一鍵完成 ACL、Secrets、命名空間配置
│   ├── consul_server.yml       # Consul Server 叢集部署
│   ├── nomad_{server,client}.yml # Nomad 叢集與 Agent 部署
│   ├── harbor_install.yml      # Harbor 與 Robot 帳號自動化
│   ├── minio_cluster.yml       # MinIO 叢集部署與憑證收集
│   └── README_init_server.md   # 初始化流程詳細說明
├── services-tf/                # Terraform 服務層 declarative 配置
│   ├── env/<env>/configs/      # 各服務宣告 (Nomad / Consul / Gateway / KV)
│   ├── modules/                # Nomad Jobs、Routes、Intentions、CSI Volume 等子模組
│   ├── main.tf                 # 統一組態入口
│   └── README.md               # 服務層使用指引
├── claudedocs/                 # Nomad / Harbor 深入操作手冊 (中英文)
├── docker-compose.yml          # 本地多節點 Consul / Nomad 測試場景
└── centos-dockerfile/          # 測試用 CentOS 基底映像建置腳本
```

## 前置需求
- Python 3.9+、Ansible 2.14 以上，建議使用虛擬環境 `python -m venv .venv`。
- Terraform 1.6 以上。
- AWS CLI 或等效工具，以讀寫 Secrets Manager。
- 具備目標主機 SSH 金鑰（預設 `~/.ssh/DEV-ROOT-OPENSSH`）與 `setup-ansible/vault_pass.txt`。
- 選用：Docker 與 Docker Compose（供本地測試）。

## 快速開始

### 1. 使用 Ansible 建立控制平面
```bash
cd setup-ansible

# 乾跑檢查
ansible-playbook -i dev.ini init_cluster.yml --check

# 實際部署 dev 環境
ansible-playbook -i dev.ini init_cluster.yml \
  -e "environment=dev" \
  -e "aws_access_key_id=..." \
  -e "aws_secret_access_key=..."
```
- `init_cluster.yml` 會執行 Consul / Nomad ACL bootstrap、建立必要 Nomad namespaces、同步 Secrets 至 `ard/token/cloud-native/<env>`。
- Harbor、MinIO 可分別透過 `harbor_install.yml`、`minio_cluster.yml` 部署；若僅需個別角色，可使用 `--tags` 或直接指定 Playbook。
- 環境參數優先序：`host_vars` > `group_vars/<env>.yml` > `group_vars/all.yml` > `roles/*/vars` > `roles/*/defaults`。敏感值請使用 `ansible-vault edit` 進行維護。

**常用 Playbook**
- `consul_server.yml`：部署 / 更新 Consul Server 叢集。
- `consul_agent.yml`：在應用節點安裝 Consul Agent 與 Envoy。
- `nomad_server.yml`、`nomad_client.yml`：建置 Nomad Server / Client。
- `harbor_install.yml`：安裝 Harbor 與自動建立 Robot 帳號與 Secrets。
- `sync_tokens.yml`：重新同步 Consul / Nomad / Harbor / MinIO 憑證至 AWS Secrets。

### 2. 使用 Terraform 宣告服務
```bash
cd services-tf

# 設定環境檔
cp env/dev/terraform.tfvars env/dev/terraform.auto.tfvars

# 初始化與部署
terraform init -backend-config=backend-config-dev-sit.hcl
terraform workspace select dev || terraform workspace new dev
terraform plan  -var-file=env/dev/terraform.tfvars
terraform apply -var-file=env/dev/terraform.tfvars
```
- `env/<env>/configs/**/config.yaml` 描述 Nomad Job、Consul Routes、Intentions、KV、外部服務等，詳細格式請參考 `services-tf/README.md`。
- 預設會從 AWS Secrets Manager (`ard/token/cloud-native/<env>`、`ard/token/minio/<env>`、`ard/token/harbor/<env>`) 取得 tokens 與憑證，如需覆寫可於 tfvars 指定。

### 3. 啟動本地測試環境（選用）
```bash
# 建置本地 CentOS 映像
docker build -t my-centos ./centos-dockerfile

# 啟動多節點實驗環境
docker compose up -d

# 使用 local inventory 驗證
cd setup-ansible
ansible-playbook -i local.ini consul_server.yml
ansible-playbook -i local.ini consul_agent.yml
```
多個容器已配置 `cgroup`、`tmpfs` 等參數，可用於驗證 Consul、Nomad、Harbor、MinIO 互動流程。

## Secrets 與憑證管理
- 共用 `roles/aws_secrets` 將各角色收集的憑證寫入 AWS Secrets Manager。
- 支援 `skip_aws_upload=true` 乾跑模式，適合測試或落地前驗證。
- Secret 命名慣例：
  - `ard/token/cloud-native/<env>`：Consul / Nomad tokens 與 metadata。
  - `ard/token/harbor/<env>`：Harbor 管理者密碼、Robot 帳號資訊。
  - `ard/token/minio/<env>`：MinIO S3 access / secret key 與端點資訊。

## 開發與維運建議
- 正式部署前先執行 `ansible-playbook --check`、`terraform plan` 驗證變更。
- Nomad namespaces（如 `services`、`consul-gateway`）由 `init_cluster.yml` 建立，Terraform 僅假設其存在。
- 建議於 DEV / SIT 驗證流程後再推往生產，同時保留 `skip_aws_upload` 以避免覆寫正式 Secrets。
- 調整資源規格時，可於 `services-tf/variables.tf` 的 `resource_profiles` 或單一服務 `config.yaml` 中設定。

## 相關文件
- `setup-ansible/README_init_server.md`：ACL Bootstrap、Secrets 上傳流程詳解。
- `claudedocs/NOMAD_INSTALLATION*.md`、`claudedocs/HARBOR_INSTALLATION*.md`：Nomad / Harbor 深入安裝說明。
- `services-tf/README.md`：服務宣告格式與 Terraform 模組輸入輸出說明。
- `setup-ansible/roles/*/defaults/main.yml`：各角色可覆寫參數。

如需新增服務或環境，請先檢視現有變數優先序與 AWS Secrets 命名，確保 IaC 流程維持冪等、可回溯與安全。
