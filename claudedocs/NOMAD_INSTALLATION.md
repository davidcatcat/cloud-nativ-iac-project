# Nomad 叢集部署指南

`nomad_server.yml` 與 `nomad_client.yml` 透過 Ansible 自動化建立 HashiCorp Nomad 叢集，並與 Consul 服務網格及 Docker/CNI 整合。本文整理部署流程、主要設定與疑難排解建議，協助快速完成控制平面與資料平面節點建置。

## 前置需求
- Consul 叢集與 ACL 已由 `init_cluster.yml` 初始化，並將 Token 寫入 AWS Secrets Manager。
- 目標主機可由 Ansible 控制端透過 SSH（root 或具 sudo 權限帳號）存取。
- 若為 Client 節點，需具備 Docker CE 與 CNI 插件部署所需的網路與套件倉庫存取權限。
- 建議先準備 inventory 群組：
  - `NOMAD_SERVER`: Nomad 控制平面節點
  - `NOMAD_CLIENT`: Nomad 資料平面節點

## 快速開始

```bash
# 部署 Nomad Server 節點
ansible-playbook -i dev.ini nomad_server.yml

# 部署 Nomad Client 節點
ansible-playbook -i dev.ini nomad_client.yml
```

常用變數：
- `nomad_node_type`: `server` 或 `client`（預設於各 Playbook 中）。
- `target_env`: 影響 Consul/Nomad Token 讀取與報告內容（可透過 extra-vars 指定）。
- `skip_docker_install`: Client 端測試環境可設為 `true`，略過 Docker 安裝。

## 部署流程摘要

### Server 節點
1. **參數驗證**：確認 `nomad_node_type` 為 `server`、inventory 內含 `NOMAD_SERVER` 群組、網路介面可用。
2. **系統依賴**：安裝 `unzip`、`curl`、`ca-certificates` 等套件。
3. **使用者/目錄**：建立 `nomad` 系統帳號與 `/opt/nomad`、`/etc/nomad.d` 等目錄。
4. **Binary 安裝**：下載指定版本 Nomad（預設 1.10.3）至 `/usr/local/bin/nomad`。
5. **設定產生**：
   - `nomad_server_config.hcl`（含 Consul ACL Token、Retry Join、TLS/ACL 設定）
   - `nomad.service` systemd 單元檔
6. **服務啟動**：重載 systemd、啟動 Nomad 並等待 4646 埠開放。
7. **叢集驗證**：呼叫 `/v1/status/leader` 確認 Leader 選舉成功。

### Client 節點
1. **參數驗證**：確認 `nomad_node_type` 為 `client`，並可取得 `NOMAD_SERVER` 列表。
2. **系統依賴**：同 Server。
3. **Docker 安裝**：安裝 Docker CE、Buildx、Compose Plugins；設定 `/etc/docker/daemon.json` 與防火牆。
4. **CNI 安裝**：建立 `/opt/cni/{bin,config}`，下載 CNI Plugins v1.6.2 與 `consul-cni` 1.8.0，設定核心模組與 sysctl。
5. **使用者/目錄**：建立 `nomad` 使用者、分配/Volume 目錄（含 `volumes/shared`、`volumes/minio` 等）。
6. **設定產生**：
   - `nomad_client_config.hcl`（指定 Server 列表、CNI 路徑、保留資源）
   - CNI Bridge 設定檔 `cni_bridge.conflist`
   - systemd 服務檔
7. **服務啟動**：啟動 Nomad、等待 4646 埠開放並驗證節點註冊狀態。

## 主要設定參數

| 類別 | 變數 | 預設來源 | 說明 |
|------|------|----------|------|
| 一般 | `nomad_version` | `roles/nomad/defaults/main.yml` | 部署 Nomad 版本 |
| 一般 | `nomad_data_dir` | `group_vars/all.yml` | Nomad 資料存放路徑（預設 `/opt/nomad`） |
| 一般 | `nomad_consul_address` | `roles/nomad/defaults/main.yml` | Consul API 位址，用於服務註冊與 ACL |
| Server | `nomad_server_bootstrap_expect` | `roles/nomad/defaults/main.yml` | 預期 Server 節點數；依 inventory 自動算出 |
| Server | `nomad_server_encrypt` | `roles/nomad/defaults/main.yml` | Gossip 加密金鑰，預設空值 |
| Client | `nomad_server_addresses` | Playbook 動態計算 | 連線的 Server RPC 清單（`IP:4647`） |
| Client | `nomad_client_enabled` | `roles/nomad/defaults/main.yml` | 是否啟用 Client 模式 |
| Client | `nomad_client_node_class` | 同上 | 節點分類，可供 Job 約束使用 |
| CNI | `cni_plugin_version` | `roles/nomad/defaults/main.yml` | CNI 參考插件版本 |
| Docker | `nomad_docker_insecure_registries` | `group_vars/all.yml` | 允許的 Insecure Registry（Harbor） |

> 詳細變數請參考 `roles/nomad/defaults/main.yml` 與各環境 group_vars。

### 服務設定範本重點

**Server (`nomad_server_config.hcl.j2`)**
- 啟用 `server {}` 區塊並關閉 client 模式。
- `server_join.retry_join` 由 inventory 中的 `NOMAD_SERVER` IP 自動生成。
- `consul.token` 從環境變數（或 Secrets Manager）取得，用於 ACL 整合。
- 預設啟用 `ui`, `acl`, `telemetry`，可視需求調整。

**Client (`nomad_client_config.hcl.j2`)**
- 啟用 `client {}`、指定 `servers`、設定 CNI 路徑與預留資源。
- 建立 Host Volumes（如 `volumes/shared`、`volumes/minio`）供 CSI/應用使用。
- 預設整合 Envoy 版本：`envoyproxy/envoy:v1.31.8`，對應 Consul Connect。

## 部署後驗證

```bash
# 確認 Server 狀態（任一 Server 節點）
nomad server members
nomad status
curl http://localhost:4646/v1/status/leader

# 確認 Client 註冊與資源
nomad node status
nomad node status <node-id>

# 確認 Consul 服務與健康狀態
consul catalog services
consul catalog nodes -service=nomad
```

若已啟用 ACL，可使用 `nomad acl bootstrap` 產生的管理 Token 或 `init_cluster.yml` 寫入 Secrets 的 Token 進行驗證。

## 疑難排解

| 問題 | 可能原因 | 參考解法 |
|------|----------|----------|
| Server 無法成為 Leader | ACL Token 缺失、Gossip Port 未通 | 重新同步 `ard/token/cloud-native/<env>` 中 token；確認 4647/4648 開放 |
| Client 未註冊 | CNI 未安裝、Docker 未啟動、ACL 拒絕 | 檢查 `/opt/cni/bin`、`systemctl status docker`、`journalctl -u nomad` |
| Job 無法啟動 | Host Volume 不存在、資源不足 | 確認 `/opt/nomad/volumes/*` 權限與磁碟空間；調整 `nomad_client_reserved_*` |
| Consul 整合失敗 | Token 錯誤或 Connect 未啟用 | 確認 `nomad_consul_token`、`consul env`；檢查 Consul Intentions |
| CNI Bridge 無法建立 | Kernel Module 未載入 | 確保 `bridge`, `br_netfilter` 模組已載入並於 `/etc/modules-load.d` 中設定 |

可透過 `ansible-playbook ... --tags docker` 或 `--tags cni` 重新執行特定段落；若需重新安裝 Nomad binary，可 `--tags nomad_binary`。

## 後續作業建議
- 使用 `setup-ansible/sync_tokens.yml` 定期同步 Nomad/Consul Token 至 Secrets Manager。
- 透過 `services-tf/` 管理 Nomad Job、Consul Routes 與 CSI Volume。
- 針對 Client 節點建立監控（CPU、記憶體、磁碟、Docker/Containerd 狀態）與日誌收集，以利故障診斷。

## 參考資源
- `setup-ansible/roles/nomad/`：角色 defaults、tasks、templates 詳細內容。
- `setup-ansible/README.md`：控制平面部署大綱。
- HashiCorp 官方文件：[Nomad Docs](https://developer.hashicorp.com/nomad/docs)、[Consul Connect](https://developer.hashicorp.com/consul/docs/connect)。
