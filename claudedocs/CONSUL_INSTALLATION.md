# Consul 叢集部署指南

`consul_server.yml` 與 `consul_agent.yml` 透過 Ansible 角色 `consul` 建置 HashiCorp Consul 控制平面與資料平面節點，並整合 Consul Connect ACL、DNS 與 Envoy。本文整理部署流程、主要設定與疑難排解要點，協助快速完成 Consul 服務網格核心元件。

## 前置需求
- 目標主機為 CentOS/RHEL 8+ 或相容發行版，可由 Ansible 控制端透過 SSH 取得 root/sudo 權限。
- 建議於部署前執行 `setup-ansible/init_cluster.yml` 完成 ACL bootstrap，並確認 `ard/token/cloud-native/<env>` 已寫入管理 Token。
- Inventory 應定義：
  - `CONSUL_SERVER`：Consul Server 節點（建議 ≥3 台以形成 Raft 叢集）
  - `CONSUL_CLIENT`：Consul Agent/Envoy 節點（資料平面）
- 確保必要埠號開放（TCP/UDP 8300、8301、8302、8500、8600、19000 等）。
- 於 `group_vars/<env>.yml` 或 `host_vars` 準備所需的 ACL Token、Retry Join、DNS Recursor 等參數。

## 快速開始

```bash
# 部署 Consul Server 節點
ansible-playbook -i dev.ini consul_server.yml \
  -e "target_env=dev"

# 部署 Consul Agent + Envoy 節點
ansible-playbook -i dev.ini consul_agent.yml \
  -e "target_env=dev"
```

常用 extra-vars：
- `target_env`：決定 Secrets 命名及報表輸出（預設 `dev`）。
- `consul_node_type`：可覆寫為 `server` 或 `agent`（預設由 Playbook 決定）。
- `skip_dnsmasq`：若部分節點不需 dnsmasq，可在 `CONSUL_CLIENT` 中透過 Host Vars 控制。

## 部署流程摘要

### Server 節點
1. **參數驗證**：確認 `consul_node_type="server"`、網路介面存在、`CONSUL_SERVER` 群組定義。
2. **系統依賴**：安裝 `unzip`、`curl`、`jq`、`ca-certificates`、`bind-utils` 等套件。
3. **使用者與目錄**：建立 `consul:consul` 系統帳號，並建立 `/etc/consul.d`、`/opt/consul/server_<host>`、`/var/log/consul`。
4. **Binary 安裝**：下載 Consul（預設 1.20.6）至 `/usr/local/bin`，版本不符時自動更新。
5. **設定檔渲染**：
   - `consul_config.json`：包含 datacenter、ACL、Connect、Retry Join、DNS/HTTP/GRPC Ports 等設定。
   - `consul.service` systemd 單元，啟動參數使用 `-server -data-dir ... -config-file ...`。
6. **服務啟動與驗證**：啟動 systemd 服務，等待 8500 埠開放，驗證 `/v1/status/leader` 取得 Leader。

### Agent 節點
1. **參數驗證**：確認 `CONSUL_SERVER` 群組存在，並取得 Retry Join 列表。
2. **系統依賴**：安裝 `unzip`、`curl`、`jq`、`ca-certificates`、`dnsmasq` 等套件。
3. **使用者與目錄**：建立 `consul:consul`、`/opt/consul/agent_<host>` 及 `/etc/consul.d`。
4. **Binary 與設定**：同 Server，但 `server=false` 並啟用 `recursors`、`enable_script_checks`。
5. **systemd 服務**：`consul agent -config-dir=/etc/consul.d`，啟動後等待 8500 埠可用。
6. **DNS/網路整合**（由 `consul_agent.yml` post tasks 執行）：
   - `network_manager`：設定 NetworkManager 讓 127.0.0.1 解析 `.consul`。
   - `dnsmasq_consul`：設定 dnsmasq 轉送 `.consul` 查詢至 127.0.0.1:8600 並保留原本 recursor。

## 主要設定參數

| 類別 | 變數 | 預設來源 | 說明 |
|------|------|----------|------|
| 版本 | `consul_version` | `group_vars/all.yml` | 部署 Consul 版本（1.20.6） |
| 網路 | `consul_bind_address` | `group_vars/all.yml` | 綁定位址，預設為 `ansible_default_ipv4.address` |
| 網路 | `consul_client_address` | 同上 | HTTP/GRPC 監聽位址，預設 `0.0.0.0` |
| ACL | `consul_acl_enabled` / `consul_acl_default_policy` | 同上 | 預設啟用 ACL 並為 `deny` |
| Connect | `consul_connect_enabled` | 同上 | 啟用 Consul Connect |
| DNS | `consul_server_dns_port` / `consul_server_http_port` | `roles/consul/vars/main.yml` | DNS/HTTP 端口（8600/8500） |
| Agent | `consul_agent_recursors` | `group_vars/all.yml` 或環境特定 | Agent DNS 轉遞清單 |
| 目錄 | `consul_data_dir_base` | `group_vars/all.yml` | 資料目錄根目錄（`/opt/consul`） |
| Token | `consul_acls`、`consul_tokens` | `group_vars/<env>.yml` | 根據環境覆寫管理/Agent Token |

> 更完整的參數請參考 `roles/consul/defaults/main.yml`、`group_vars/<env>.yml`。

### `consul_config.json` 重點
- `retry_join` 會使用 `CONSUL_SERVER` 群組所有主機 IP。
- Server 節點自動設定 `bootstrap_expect = len(CONSUL_SERVER)`。
- Agent 節點啟用 `recursors`、`enable_script_checks`。
- ACL 與 Connect 依照變數啟用，可透過 `consul_token_server`、`consul_token_agent` 等變數覆寫。

### systemd 服務 (`consul.service.j2`)
- 使用 `consul` 系統帳號執行，預設空的 `CONSUL_HTTP_TOKEN`（建議於 `/etc/consul.d` 內設定）。
- `ExecStart` 會依節點型態帶入 `-server` 或純 Agent。
- `LimitNOFILE=65536`，確保大量連線時不會觸發限制。

## 部署後驗證

```bash
# Server 節點：檢查叢集狀態
consul members
consul operator raft list-peers
curl http://127.0.0.1:8500/v1/status/leader

# Agent 節點：檢查與 Server 連線
consul members
consul catalog services

# DNS 驗證（Agent）
dig @127.0.0.1 -p 8600 consul.service.consul
dig @127.0.0.1 service-name.service.consul
```

若啟用 ACL，請使用 `init_cluster.yml` 寫入 Secrets 的 Tokens 或 `consul login` 取得新的管理 Token。

## 故障排除

| 問題 | 可能原因 | 建議處理 |
|------|----------|----------|
| Server 未產生 Leader | ACL Token 缺失、8300/8301 未開放 | 檢查 Secrets Manager Token、Firewall，重新啟動服務 |
| Agent 無法加入 | `retry_join` 無法解析、ACL denied | 確認 `CONSUL_SERVER` IP、`consul_acl_tokens` 是否正確 |
| DNS 查詢失敗 | dnsmasq 未啟動或 127.0.0.1 未加入 resolv.conf | 檢查 `network_manager` 結果、`systemctl status dnsmasq` |
| Consul 服務未啟動 | 設定檔驗證失敗 | `consul validate /etc/consul.d/consul_config.json`、檢查日誌 `/var/log/consul` |
| Envoy/Connect 啟動失敗 | Connect CA 未初始化或 Token 不符 | 確認 `init_cluster.yml` 已執行、Token 具備所需權限 |

診斷指令：

```bash
systemctl status consul
journalctl -u consul -f
/usr/local/bin/consul validate /etc/consul.d/consul_config.json
```

## 後續建議
- 定期執行 `setup-ansible/sync_tokens.yml` 更新 Consul/Nomad/Harbor Tokens。
- 使用 `services-tf/` 管理 Consul Routes、Intentions、KV 與 Nomad Jobs，確保宣告式維運。
- 建立監控與告警（Prometheus、Grafana、Alertmanager），關注 Raft 健康度、ACL 拒絕、資源使用。
- 若需 TLS/加密 gossip，可擴充 `consul.service.j2` 與 `consul_config.json.j2`，並將憑證存放於安全位置。

## 參考資源
- `setup-ansible/roles/consul/`：角色預設值、Tasks、Templates 詳細內容。
- `setup-ansible/README.md`：控制平面部署流程總覽。
- HashiCorp 官方文件：[Consul Docs](https://developer.hashicorp.com/consul/docs)、[Service Mesh](https://developer.hashicorp.com/consul/docs/connect)。
