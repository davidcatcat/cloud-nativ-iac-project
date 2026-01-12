# Nomad Job 技術文檔

本文件基於現有的 Nomad Job 設定檔案，介紹如何編寫和設定 Nomad Jobs。

## 目錄

1. [Job 基本結構](#job-基本結構)
2. [Namespace 命名空間](#namespace-命名空間)
3. [Job 類型](#job-類型)
4. [約束條件 (Constraints)](#約束條件-constraints)
5. [Group 設定](#group-設定)
6. [Task 設定](#task-設定)
7. [網路設定](#網路設定)
8. [Consul Connect 整合](#consul-connect-整合)
9. [CSI 儲存卷](#csi-儲存卷)
10. [生命週期鉤子](#生命週期鉤子)
11. [資源分配](#資源分配)
12. [部署策略](#部署策略)
    - [Update Block 更新策略](#update-block-更新策略)
    - [Health Check 配置](#health-check-配置)
    - [Restart 策略](#restart-策略)
13. [環境變數](#環境變數)
14. [Terraform 模板變數](#terraform-模板變數)

## Job 基本結構

Nomad Job 是 Nomad 叢集中工作負載管理的核心概念，採用階層式的組織架構來定義和管理應用程式的部署規格。這種階層式設計提供了靈活且強大的方式來描述複雜的應用程式部署需求，同時保持配置的清晰性和可維護性。

Nomad Job 的結構採用三層架構設計：Job（工作）作為最上層的邏輯容器，Group（群組）作為中間的資源分配單元，Task（任務）作為最底層的執行實體。這種設計模式允許開發者在不同層級定義適當的配置，實現資源的有效分配和管理。

```hcl
job "job-name" {
  type        = "service"
  datacenters = ["dc1"]
  namespace   = "default"
  
  group "group-name" {
    count = 1
    
    task "task-name" {
      driver = "docker"
      # task configuration
    }
  }
}
```

**Job** 層級定義了整個工作負載的全域屬性和行為規範。Job 名稱作為整個叢集中的唯一識別符，必須在指定的命名空間內保持唯一性。Job 類型決定了 Nomad 如何調度和管理這個工作負載，包括其生命週期、重啟策略和資源分配模式。資料中心列表指定了此 Job 可以部署到的目標環境，提供了地理分佈和災難復原的基礎。命名空間則為多租戶環境提供了邏輯隔離機制，確保不同團隊或環境的工作負載不會相互干擾。

**Group** 層級承擔著資源規劃和實例管理的責任，它定義了一組相關任務的部署規模、網路配置、儲存需求和放置策略。Group 中的所有 Task 將會被調度到同一個 Nomad 節點上執行，這種設計確保了緊密相關的服務可以共享本機資源，同時簡化了服務間的通訊配置。

**Task** 層級則專注於具體的執行細節，包括容器映像檔、執行參數、環境變數、資源限制和健康檢查等。每個 Task 代表一個實際運行的程序，可以是 Docker 容器、二進制執行檔或其他 Nomad 支援的驅動程式類型。

## Namespace 命名空間

Namespace 在 Nomad 中扮演著多租戶隔離和資源管理的核心角色，它不僅僅是一個簡單的分組機制，更是整個叢集治理策略的重要組成部分。透過命名空間，組織可以在單一 Nomad 叢集中實現不同團隊、專案或子系統之間的邏輯隔離，同時維持運營效率和資源共享的最佳平衡。

在實務運用中，Namespace 的設計理念應該以功能分類為主，而非傳統的環境分離。由於現代雲原生建築中，每個部署環境（如開發、測試、生產）通常都擁有獨立的基礎設施和叢集，因此命名空間的劃分更適合以服務的架構角色和責任領域為基礎。這種功能導向的命名空間策略帶來了諸多優勢：首先，它能夠更清楚地區分基礎設施服務與業務應用服務，使得系統管理者和開發者能夠快速識別不同服務的角色和重要性。其次，這種分類方式便於實施差異化的管理策略，例如為基礎設施服務設定更嚴格的資源限制和安全策略。

基於這種設計理念，我們推薦使用兩個主要的命名空間來組織不同類型的服務：

```hcl
# 1. Consul Gateway 命名空間 - 基礎架構服務
job "http-api-gateway" {
  namespace = "consul-gateway"
  # HTTP API Gateway 服務...
}

job "terminating-gateway" {
  namespace = "consul-gateway"
  # Terminating Gateway 服務...
}

# 2. Services 命名空間 - 業務應用服務  
job "echo-server" {
  namespace = "services"
  # Echo 測試服務...
}

job "count-api" {
  namespace = "services"
  # Count API 服務...
}

job "dashboard" {
  namespace = "services"
  # Dashboard 前端服務...
}

job "ard-api" {
  namespace = "services"
  # ARD 業務 API...
}

job "tcg-lott-web" {
  namespace = "services"
  # TCG-LOTT 彩票服務...
}
```

**consul-gateway 命名空間**專門用於承載 Consul Connect 服務網格的核心基礎設施元件。這個命名空間中的服務擁有特殊的架構角色，它們不僅僅是普通的應用程式，更是整個服務網格通訊架構的重要組成部分。HTTP API Gateway 負責處理外部來源的要求路由和負載平衡，Terminating Gateway 則主要處理內部服務對外部系統的連接需求。這些服務通常需要較高的穩定性和安全性保障，因此將它們獨立分組有助於實施更精細的運維策略。

**services 命名空間**則統一管理所有的業務應用程式和功能服務。這些服務包括但不限於：用戶面向的 Web 應用程式、RESTful API 服務、資料處理引擎、業務邏輯處理器以及第三方系統整合介面。將這些服務統一管理在同一個命名空間中，有助於簡化服務間的發現和通訊配置，同時也便於開發團隊進行統一的管理和監控。

## Job 類型

Nomad 提供了三種主要的 Job 類型，每種類型都對應不同的工作負載模式和生命週期管理需求。選擇適當的 Job 類型對於確保應用程式的正常運作和資源的有效利用至關重要。每種 Job 類型都具有獨特的調度特性、重啟行為和資源分配策略，理解這些差异有助於做出最佳的架構決定。

**Service Job** 是最常用的 Job 類型，專門設計用於長期運行的服務應用程式。這類型的 Job 具有持續性的特質，Nomad 會確保它們始終保持運行狀態，並在出現故障或節點失效時自動重新启動。Service Job 支援精細的負載平衡、滾動更新、健康檢查等進階功能，非常適合 Web 應用程式、API 服務、資料庫系統以及其他需要連續提供服務的應用程式。

```hcl
job "http-api-gateway" {
  type        = "service"
  datacenters = ["dc1"]
  namespace   = "consul-gateway"
  
  # job configuration
}
```

**System Job** 則採用不同的部署策略，它會在每個符合條件的 Nomad 節點上只部署一個實例。這種特性使得 System Job 非常適合部署系統級的基礎設施元件，例如監控代理程式、日誌收集器、CSI 儲存驅動程式或安全代理程式。System Job 的調度行為也比較特殊，它們通常具有更高的優先級，並且在新節點加入叢集時會自動部署。

```hcl
job "plugin-s3-controller" {
  type        = "system"
  datacenters = ["dc1"]
  
  # job configuration
}
```

**Batch Job**（雖然在現有的配置檔案中沒有直接使用，但值得了解）則是用於一次性或定期執行的任務。這類型的 Job 會執行到完成為止，適合資料處理、備份作業、報告生成等場景。

## 約束條件 (Constraints)

約束條件是 Nomad 中一個功能強大且精細的調度控制機制，它允許管理者和開發者精確控制 Job 的部署位置和運行環境。透過約束條件，組織可以實現資源的最佳化分配、安全策略的強制執行、以及效能最佳化等目標。約束條件的運作原理基於節點屬性的匹配機制，它在 Job 調度階段進行評估，只有滿足所有約束條件的節點才會被考慮作為部署目標。

**節點類別約束**是最常用的約束類型之一。它利用 Nomad 節點的內建分類系統來區分不同類型的節點，例如運算節點、儲存節點、或特殊用途節點。這種分類方式不僅便於資源管理，更能確保特定類型的工作負載被部署在最適合的硬體環境中。例如，在我們的配置中，Gateway 服務被限制只能在「compute」類別的節點上執行，這確保了這些網路密集型的服務能夠獲得充足的運算資源和網路頁寬。

```hcl
constraint {
  attribute = "${node.class}"
  value     = "compute"
}
```

**節點名稱約束**則提供了更精細的控制粒度，允許管理者指定特定的節點名稱或節點列表來部署 Job。這種方式特別適用於需要特定硬體資源或違合特定規範要求的應用程式。例如，某些應用程式可能需要部署在具有特殊 GPU 資源的節點上，或者為了滿足資料局部性要求而需要部署在特定地理位置的節點上。透過 `set_contains_any` 操作符，系統可以在多個候選節點中選擇任意一個符合條件的節點，這種靈活性確保了高可用性和負載分散。

```hcl
constraint {
  attribute = "${node.unique.name}"
  operator  = "set_contains_any" 
  value     = "${allowed_nodes}"
}
```

Nomad 的約束系統支援多種操作符，每種操作符都提供了不同的匹配邏輯和適用場景。等於和不等於操作符適用於精確匹配，集合操作符適用於多值選擇，而正則表達式匹配則為複雜的文本模式匹配提供了強大的靈活性。這些操作符的合理使用可以幫助組織建立精細且高效的調度策略：

- **`=`** 和 **`!=`** - 適用於精確匹配或排除特定值
- **`set_contains`** 和 **`set_contains_any`** - 適用於集合成員資格檢查
- **`regexp`** - 適用於複雜的文本模式匹配需求

## Group 設定

Group 是 Nomad 任務組織的中間層，它定義了一組相關任務的部署策略、資源分配和放置規則。Group 級別的配置直接影響任務的調度行為、可用性和效能表現。正確的 Group 配置能夠確保應用程式在分散式環境中的穩定運行和合理的資源利用。

### 基本 Group 配置

Group 的核心配置包括實例數量控制和基本的調度參數。實例數量決定了服務的處理能力和可用性水準，而調度參數則影響任務在叢集中的分佈和執行策略：

```hcl
group "gateway" {
  count = ${gateway_count}  # 實例數量，通常通過變數控制
  
  # 更新策略
  update {
    max_parallel     = 1      # 同時更新的最大實例數
    min_healthy_time = "30s"  # 實例健康運行的最小時間
    healthy_deadline = "5m"   # 更新健康檢查的最大等待時間
    auto_revert      = true   # 更新失敗時自動回滾
  }
  
  # 重啟策略
  restart {
    attempts = 3       # 重啟嘗試次數
    delay    = "10s"   # 重啟間隔時間
    interval = "5m"    # 重啟嘗試的時間窗口
    mode     = "fail"  # 超出重啟次數後的處理方式
  }
}
```

### Spread 分散部署策略

Spread 配置是確保應用程式高可用性的重要機制，它指導 Nomad 調度器將任務實例盡可能分散到不同的節點上，避免單點故障的風險。這種策略特別適合關鍵服務和需要負載分散的應用：

```hcl
group "gateway" {
  # 確保實例在不同節點上分散部署
  spread {
    attribute = "${node.unique.name}"  # 基於節點唯一名稱分散
    weight    = 100                    # 分散權重（0-100）
  }
  
  # 多層級分散策略
  spread {
    attribute = "${node.datacenter}"   # 跨資料中心分散
    weight    = 50                     # 較低權重，次要考量
  }
  
  # 基於節點類別的分散
  spread {
    attribute = "${node.class}"
    weight    = 75
    
    # 指定目標分佈
    target "compute" {
      percent = 70    # 70% 的實例部署在 compute 節點
    }
    target "storage" {
      percent = 30    # 30% 的實例部署在 storage 節點
    }
  }
}
```

**Spread 策略的工作原理**：
- **均勻分佈**：Nomad 會嘗試在指定屬性的不同值之間均勻分佈任務
- **權重控制**：較高的權重使該分散策略具有更高的優先級
- **軟約束**：Spread 是軟約束，不會阻止調度，但會影響調度決策
- **多重條件**：可以同時使用多個 spread 規則來實現複雜的分佈策略

**常用的 Spread 屬性**：
- `${node.unique.name}` - 節點唯一名稱（最常用）
- `${node.datacenter}` - 資料中心
- `${node.class}` - 節點類別
- `${attr.platform.aws.instance-type}` - AWS 實例類型
- `${meta.rack}` - 機架位置（需要在節點元數據中設定）


## Task 設定和 Docker 驅動程式

Docker 驅動程式是 Nomad 中使用最廣泛的任務驅動程式，它提供了完整的容器化應用執行環境。在企業環境中，Docker 驅動程式不僅需要處理基本的容器執行需求，更要解決安全認證、資源限制、網路配置和儲存掛載等複雜問題。理解 Docker 驅動程式的進階配置對於建置生產級別的容器化平台至關重要。

**私有映像庫整合**是企業環境中的核心需求。大多數組織都會建立自己的容器映像倉庫來確保映像的安全性、合規性和可用性。Nomad 的 Docker 驅動程式提供了靈活的認證機制來支援各種私有映像庫：

```hcl
task "api" {
  driver = "docker"
  
  config {
    image = "${envoy_image}"
    
    args = [
      "--config-path", "${NOMAD_ALLOC_DIR}/envoy-bootstrap.json",
      "--log-level", "info"
    ]
    entrypoint = ["/bin/sh", "-c"]
    
    # 私有映像庫認證配置
    auth {
      username       = "docker"
      password       = "secure-password"
      server_address = "10.80.0.77:80"
    }
    
    # 安全設定（需要時使用）
    privileged = true
    
    # 環境變數設定
    environment = {
      NODE_ENV = "production"
      LOG_LEVEL = "info"
      CONSUL_HTTP_ADDR = "${CONSUL_HTTP_ADDR}"
    }
    
    # 儲存卷掛載
    volumes = [
      "/opt/data:/data:rw"
    ]
    
    # 容器基本設定
    hostname = "api-server"
    work_dir = "/app"
  }
}
```

**安全最佳實踐**在 Docker 配置中至關重要。避免使用 `privileged = true` 除非絕對必要，而是使用 `cap_add` 和 `cap_drop` 來精細控制容器能力。此外，始終使用非 root 用戶運行容器，並限制容器對宿主機資源的訪問。

**映像管理策略**包括適當的標籤使用、映像版本控制和安全掃描。在生產環境中，建議使用具體的映像標籤而非 `latest`，並定期更新基礎映像以修復安全漏洞。

**資源限制和監控**：除了 Nomad 的資源配置外，Docker 層級的資源限制提供了額外的保護。`memory_hard_limit` 確保容器不會超出指定的記憶體使用量，而適當的日誌配置防止日誌檔案無限增長。

## 網路設定

Nomad 的網路管理系統提供了多種網路模式來滿足不同的應用場景和安全需求。在現代容器化環境中，網路配置不僅影響應用程式的通訊能力，更直接關係到安全隔離、效能最佳化和服務發現的實現。Bridge 網路模式是最常用且功能最完整的網路配置方式，它為每個 Task Group 創建了獨立的網路命名空間，提供了良好的隔離性和靈活的端口管理能力。

**Bridge 網路模式**創建了一個隔離的網路環境，其中所有屬於同一個 Group 的 Task 共享同一個網路命名空間。這種設計使得同一個 Group 內的容器可以通過 localhost 直接通訊，同時與宿主機和其他 Group 保持網路隔離。Bridge 模式特別適合需要多個相關容器協同工作的場景，例如主應用容器配合 sidecar 代理容器的架構。

```hcl
network {
  mode = "bridge"
  
  # 靜態端口映射 - 適用於需要固定端口的服務
  port "api" {
    static = 8080          # 宿主機端口
    to     = 8080          # 容器內端口
    host_network = "public" # 可選：指定宿主機網路介面
  }
  
  # 動態端口分配 - 讓 Nomad 自動選擇可用端口
  port "metrics" {
    to = 9090              # 容器內端口固定
    # static 未指定，Nomad 會自動分配宿主機端口
  }
  
  # DNS 配置
  dns {
    servers  = ["8.8.8.8", "8.8.4.4"]
    searches = ["consul", "local"]
    options  = ["ndots:2", "timeout:5"]
  }
  
  # 主機名稱設定
  hostname = "api-server"
}
```

**端口映射策略**是 Bridge 模式中最關鍵的配置之一。靜態端口映射適用於需要固定端口號的服務，例如對外提供 API 的服務或需要與外部系統整合的服務。動態端口分配則更適合內部服務，它允許 Nomad 在部署時自動選擇可用的端口，避免端口衝突並提高部署的靈活性。服務註冊時，Consul 會記錄實際分配的端口號，確保其他服務能夠正確發現和連接。

**簡化網路配置**適用於大多數標準的微服務場景。當服務主要依賴 Consul Connect 進行服務間通訊時，可以省略複雜的端口定義，讓 Consul 的透明代理處理所有的網路路由和負載均衡：

```hcl
# 簡化配置 - 適用於標準微服務
network {
  mode = "bridge"
  # 無需顯式定義端口，由 Consul Connect 處理
}

service {
  name = "echo-server"
  port = "8080"    # 容器監聽端口
  
  connect {
    sidecar_service {
      proxy {
        transparent_proxy {}
      }
    }
  }
}
```

**主機網路模式**在某些特殊場景下也很有用，特別是對於需要高性能網路訪問或需要綁定特定網路介面的應用：

```hcl
network {
  mode = "host"
  # 直接使用宿主機網路，性能最佳但隔離性較差
}
```

## Consul Connect 整合

Consul Connect 是現代微服務架構中不可或缺的服務網格解決方案，它為服務間通訊提供了安全、可觀測和可控制的連接機制。在我們的 Nomad 環境中，Consul Connect 不僅簡化了服務發現和負載均衡，更重要的是提供了零信任網路架構的基礎設施。透過 sidecar proxy 模式，每個服務都擁有專屬的 Envoy 代理程式，負責處理所有進出流量的加密、認證和路由，確保服務間通訊的安全性和可靠性。

**服務註冊和發現機制**是 Consul Connect 的核心功能之一。當服務在 Nomad 中啟動時，它會自動向 Consul 註冊服務資訊，包括服務名稱、健康狀態、網路位置等關鍵資訊。其他服務可以透過 Consul 的 DNS 介面或 HTTP API 來發現和連接到這些服務，而無需硬編碼 IP 地址或端口號。這種動態服務發現機制為微服務架構提供了高度的靈活性和可擴展性。

```hcl
service {
  name = "count-api"
  port = "9001"

  connect {
    sidecar_service {
      proxy {
        transparent_proxy {}
      }
    }
  }
}
```

**透明代理模式**是 Consul Connect 的先進功能，它允許應用程式使用標準的服務名稱來連接其他服務，而無需知道具體的 IP 地址。例如，在 dashboard 服務中可以直接使用 `http://count-api.virtual.consul` 來連接到 count-api 服務，Consul Connect 會自動處理服務發現、負載均衡和故障轉移。

**Consul Workload Identity 配置**是現代 Consul Connect 安全機制的核心組件。透過在任務中加入 `consul` 配置區塊，可以觸發 Nomad 向 Consul 透過 Workload Identity 自動申請 Consul Token 的流程，實現無需手動管理認證憑證的安全服務註冊和通訊：

```hcl
task "my-service" {
  driver = "docker"
  
  # 啟用 Workload Identity 認證流程
  consul {
    # 空的配置區塊即可觸發 Workload Identity
    # Nomad 會自動向 Consul 申請服務 Token
  }
  
  # Consul 連接設定通過環境變數指定
  env {
    CONSUL_HTTP_ADDR = "http://${attr.unique.network.ip-address}:8500"
    CONSUL_GRPC_ADDR = "http://${attr.unique.network.ip-address}:8502"
  }
  
  config {
    image = "my-app:latest"
  }
}
```

**Workload Identity 工作原理**：當 Nomad 偵測到任務中包含 `consul` 區塊時，會自動啟動以下流程：
1. Nomad 使用本身的身份向 Consul 申請該任務的專屬 Token
2. Consul 根據 Workload Identity 策略驗證並頒發 Token
3. Token 自動注入到任務環境中，供應用程式使用
4. Token 會自動輪換，確保安全性

這種機制消除了手動管理 Consul Token 的複雜性，同時提供了更高的安全性和可運維性。

## 儲存管理

Nomad 提供了多種儲存解決方案來滿足不同應用程式的資料持久化需求。從簡單的臨時儲存到企業級的分散式儲存，每種儲存類型都有其特定的使用場景和配置方式。理解這些儲存選項對於設計可靠的容器化應用架構至關重要。

### 臨時磁碟 (Ephemeral Disk)

臨時磁碟是 Nomad 提供的本地暫時性儲存解決方案，主要用於任務執行期間的暫存資料、快取檔案和臨時工作空間。這種儲存會隨著任務的結束而被清理，適合不需要持久化的資料處理場景。

```hcl
group "api" {
  # 為整個 Group 配置臨時磁碟
  ephemeral_disk {
    size    = 300      # MB - 磁碟空間大小
    migrate = true     # 允許在節點遷移時保留資料
    sticky  = true     # 優先在相同節點重新調度
  }
}
```

**臨時磁碟特性**：
- **生命週期**：與 Task Group 綁定，任務結束後資料清除
- **共享性**：同一 Group 內的所有 Task 共享臨時磁碟空間
- **遷移能力**：`migrate = true` 時支援節點間資料遷移
- **黏性調度**：`sticky = true` 時偏好在相同節點重新部署
- **路徑訪問**：通過 `${NOMAD_ALLOC_DIR}` 環境變數存取

### CSI 持久化儲存

Container Storage Interface (CSI) 是現代容器平台中標準化儲存管理的核心技術，它為 Nomad 提供了統一的介面來管理各種類型的持久化儲存解決方案。在我們的環境中，CSI 主要用於整合 S3 相容的物件儲存，為有狀態應用提供可靠的資料持久化能力。CSI 的架構包含控制器和節點兩個主要組件，分別負責儲存卷的生命週期管理和節點級別的掛載操作。

**CSI 架構和工作原理**：CSI 系統採用分散式架構，其中 Controller 插件負責全域的卷管理操作（創建、刪除、快照等），而 Node 插件則在每個 Nomad 節點上運行，負責將儲存卷掛載到具體的容器中。這種分工使得儲存管理既具有全域一致性，又能適應分散式環境的複雜性。

**卷聲明和生命週期管理**是使用 CSI 儲存的第一步。當在 Group 級別聲明一個卷時，Nomad 會協調 CSI Controller 來確保儲存資源的可用性，並處理卷的分配和回收：

```hcl
# Group 級別的卷聲明
volume "count-volume" {
  type            = "csi"
  source          = "count-volume"      # 對應 Consul 中的 CSI 卷資源
  attachment_mode = "file-system"       # 支援：file-system, block-device
  access_mode     = "multi-node-multi-writer"  # 支援多節點同時寫入
  
  # 卷的額外參數（選用）
  parameters = {
    "bucket"    = "my-application-data"
    "region"    = "us-west-2"
    "endpoint"  = "https://s3.example.com"
  }
  
  # 掛載選項
  mount_options = [
    "allow_other",
    "default_permissions"
  ]
}
```

**卷掛載配置**決定了儲存卷在容器內的訪問方式和許可權設定。正確的掛載配置不僅影響應用程式的資料訪問效能，更關係到資料安全和一致性：

```hcl
task "api" {
  driver = "docker"
  
  # 標準卷掛載
  volume_mount {
    volume      = "count-volume"    # 引用 Group 中聲明的卷
    destination = "/mnt/s3data"     # 容器內掛載路徑
    read_only   = false             # 讀寫許可權
    
    # 選用配置
    propagation = "private"         # 掛載傳播模式
  }
  
  # 多重掛載示例（同一卷的不同路徑）
  volume_mount {
    volume      = "count-volume"
    destination = "/app/uploads"
    read_only   = false
  }
  
  # 只讀掛載示例
  volume_mount {
    volume      = "count-volume"
    destination = "/app/static"
    read_only   = true
  }
}
```

**CSI 插件配置**是整個儲存系統的基礎，它定義了儲存驅動程式的行為和能力。在我們的環境中，S3 CSI 插件需要在控制器和節點兩個層級進行部署：

```hcl
# S3 CSI Controller 插件（System Job）
csi_plugin {
  id   = "s3"
  type = "controller"
  mount_dir = "/csi"
  
  # 插件特定配置
  stage_publish_base_dir = "/local/csi"
  
  # 健康檢查超時
  health_timeout = "30s"
  
  # 插件能力聲明
  capability {
    access_mode     = "multi-node-multi-writer"
    attachment_mode = "file-system"
  }
}

# S3 CSI Node 插件（每個節點運行）
csi_plugin {
  id   = "s3"
  type = "node"
  mount_dir = "/csi"
  
  # 節點特定配置
  stage_publish_base_dir = "/local/csi"
}
```

**CSI 卷的訪問模式**決定了如何在多節點環境中共享儲存資源：

- **`single-node-writer`** - 單節點寫入，適用於傳統資料庫
- **`single-node-reader-only`** - 單節點只讀，適用於靜態內容
- **`multi-node-reader-only`** - 多節點只讀，適用於配置檔案共享  
- **`multi-node-single-writer`** - 多節點單寫入者，適用於共享日誌
- **`multi-node-multi-writer`** - 多節點多寫入者，適用於分散式檔案系統

**故障處理和恢復機制**：CSI 系統具備自動故障檢測和恢復能力。當節點故障時，CSI Controller 會自動將卷從故障節點分離並重新附加到健康節點，確保應用程式的持續可用性。

## 生命週期鉤子

生命週期鉤子是 Nomad 任務管理中的重要機制，它允許開發者在任務的特定生命週期階段執行額外的操作。這些鉤子提供了精細的控制能力，使得複雜的應用部署和管理流程能夠自動化執行。在我們的 Gateway 服務中，生命週期鉤子被廣泛用於 Envoy 配置生成、服務註冊和清理工作，確保服務的正確啟動和優雅關閉。

**Prestart Hook** 是最常用的生命週期鉤子，它在主任務啟動之前執行，通常用於環境準備、配置生成、依賴檢查等初始化工作。這種設計確保主任務在啟動時所有必要的前置條件都已滿足。在 Consul Connect 環境中，Prestart Hook 常用於生成 Envoy bootstrap 配置，這是 sidecar 代理程式正常運作的必要前提：

```hcl
# Setup task - 生成 Envoy bootstrap 配置
task "setup" {
  driver = "docker"
  
  lifecycle {
    hook    = "prestart"  # 在主任務啟動前執行
    sidecar = false       # 執行完畢後退出（非持續運行）
  }
  
  config {
    image = "${consul_image}"
    entrypoint = ["/bin/sh"]
    args = [
      "-c",
      "consul connect envoy -gateway=api -register -service=http-api-gateway -address=${NOMAD_IP_api}:${NOMAD_PORT_api} -bind-address=http-api-gateway=0.0.0.0:8080 -bootstrap > ${NOMAD_ALLOC_DIR}/envoy-bootstrap.json"
    ]
  }

  env {
    CONSUL_HTTP_ADDR = "http://${attr.unique.network.ip-address}:8500"
    CONSUL_GRPC_ADDR = "http://${attr.unique.network.ip-address}:8502"
  }

  resources {
    cpu    = 100   # 輕量級任務
    memory = 64    # 最小記憶體需求
  }
  
  # 錯誤處理策略
  restart {
    attempts = 3
    delay    = "10s"
    mode     = "fail"  # 失敗後整個 Job 失敗
  }
}
```

**Poststop Hook** 在主任務停止之後執行，主要用於清理工作、資源回收、狀態同步等收尾操作。這個鉤子確保即使在異常情況下，系統也能進行適當的清理，避免資源洩漏或狀態不一致：

```hcl
# Cleanup task - 在 job 停止時註銷服務
task "cleanup" {
  driver = "docker"
  
  lifecycle {
    hook    = "poststop"  # 在主任務停止後執行
    sidecar = false       # 清理工作完成後退出
  }
  
  config {
    image = "${consul_image}"
    entrypoint = ["/bin/sh"]
    args = [
      "-c",
      "consul services deregister -id=http-api-gateway"
    ]
  }

  env {
    CONSUL_HTTP_ADDR = "http://${attr.unique.network.ip-address}:8500"
  }

  resources {
    cpu    = 50   # 更輕量的清理任務
    memory = 32   # 最小記憶體足夠
  }
  
  # 清理任務的超時設定
  kill_timeout = "30s"
  
  # 即使清理失敗也不影響整體流程
  restart {
    attempts = 1
    mode     = "delay"
  }
}
```

**Sidecar 模式**是生命週期鉤子的另一種運行方式，當 `sidecar = true` 時，任務會與主任務並行運行，適用於監控、日誌收集、代理程式等需要持續運行的輔助服務：

```hcl
# 監控 Sidecar 示例
task "monitoring" {
  driver = "docker"
  
  lifecycle {
    hook    = "prestart"
    sidecar = true        # 持續與主任務並行運行
  }
  
  config {
    image = "prometheus/node-exporter"
    ports = ["metrics"]
  }
  
  resources {
    cpu    = 50
    memory = 64
  }
}
```

**錯誤處理和重試策略**：生命週期鉤子的失敗處理策略直接影響整個任務組的運行狀態。Prestart Hook 的失敗通常意味著主任務無法正常啟動，因此應該配置適當的重試次數和失敗模式。Poststop Hook 的失敗雖然不會影響主任務的停止，但可能導致資源清理不完整。

**最佳實踐**包括：保持鉤子任務的輕量化和冪等性、設定合理的超時時間、使用適當的日誌級別以便調試、確保鉤子任務的失敗不會阻塞正常的部署流程。在複雜的部署場景中，可以使用多個鉤子任務來分階段處理不同的初始化或清理工作。

## 資源配置最佳實踐

### 1. 資源評估原則

```hcl
# 輕量級任務 (Setup/Cleanup)
resources {
  cpu    = 50     # 最小 CPU
  memory = 64     # 最小內存
}

# 標準 Web 服務
resources {
  cpu    = 200    # 中等 CPU
  memory = 256    # 中等內存
}

# 高負載服務
resources {
  cpu    = 1000   # 高 CPU
  memory = 1024   # 高內存
}

# 內存密集型任務
resources {
  cpu    = 200    # 較低 CPU
  memory = 2048   # 高內存
}
```

### 2. 資源保留和限制

```hcl
# Nomad 1.3+ 支持資源保留
resources {
  # 最小保證資源
  cpu    = 1000   # CPU (MHz)
  memory = 512    # 內存 (MB)
  
  # 最大使用限制 (可選)
  memory_max = 1024  # 最大內存限制
}
```

### 3. 不同環境的資源策略

```hcl
# 開發環境 - 資源較少
resources {
  cpu    = 100
  memory = 128
}

# 測試環境 - 中等資源  
resources {
  cpu    = 300
  memory = 512
}

# 生產環境 - 充足資源
resources {
  cpu    = 1000
  memory = 1024
}
```

## 資源監控和調整

### 1. 資源使用監控

資源監控是確保 Nomad 任務穩定運行的關鍵環節。透過設定健康檢查，可以即時發現資源不足或服務異常的問題，並觸發相應的處理機制。

```hcl
# 在任務中添加健康檢查
service {
  name = "my-service"
  
  check {
    type     = "http"        # 檢查類型：http、tcp、script
    path     = "/health"     # 健康檢查端點路徑
    interval = "10s"         # 檢查間隔：每10秒執行一次
    timeout  = "3s"          # 超時時間：3秒內無回應視為失敗
  }
}
```

**健康檢查機制**包括多種類型：HTTP 檢查透過訪問特定端點來驗證服務可用性，TCP 檢查驗證端口連通性，Script 檢查執行自定義腳本來判斷服務狀態。當健康檢查失敗時，Consul 會將該服務實例標記為不健康，從而觸發負載均衡器移除該實例或啟動重啟策略。

### 2. 自動重啟配置

當服務因資源不足或其他原因失敗時，適當的重啟策略可以提高系統的可用性和容錯能力。重啟配置需要平衡快速恢復和避免重啟循環之間的關係。

```hcl
# 資源不足時的重啟策略
restart {
  attempts = 3             # 重啟嘗試次數：在間隔期內最多重啟3次
  interval = "5m"          # 時間窗口：5分鐘內的重啟次數限制
  delay    = "30s"         # 重啟延遲：失敗後等待30秒再重啟
  mode     = "fail"        # 重啟模式：超過嘗試次數後標記任務失敗
}
```

**重啟模式說明**：`fail` 模式在達到重啟次數上限後將任務標記為失敗並停止重啟；`delay` 模式會持續重啟但增加延遲時間；`on-failure` 僅在任務非正常退出時重啟。**最佳實踐**是根據服務特性設定合適的參數：對於關鍵服務可以設定較多的重啟嘗試次數，對於資源敏感的服務則應設定較長的延遲時間以避免資源競爭。


## 資源配置注意事項

### ⚠️ 重要提醒

1. **內存硬限制**:
   ```hcl
   resources {
     memory = 128  # 超出此限制會被 OOM Killer 終止
   }
   ```

2. **CPU 軟限制**:
   ```hcl
   resources {
     cpu = 100     # CPU 是調度權重，不是硬限制
   }
   ```

3. **節點資源檢查**:
   ```bash
   # 檢查節點可用資源
   nomad node status -verbose <node-id>
   ```

4. **資源預留**:
   ```hcl
   # Nomad 會為系統預留 20% 的資源
   # 可用資源 = 總資源 * 0.8
   ```

#### 🚨 常見錯誤

1. **資源不足**:
   ```bash
   Error: failed to find allocation for task group
   ```
   解決方案: 降低資源要求或增加節點

2. **內存洩漏**:
   ```bash
   Task killed due to memory usage
   ```
   解決方案: 增加內存限制或修復應用程式

3. **CPU 飢餓**:
   ```bash
   Task running slowly
   ```
   解決方案: 增加 CPU 分配或優化程式碼

### 動態資源管理

#### 使用 Terraform 管理資源

```hcl
# variables.tf
variable "task_resources" {
  description = "Task resource configuration"
  type = object({
    cpu    = number
    memory = number
  })
  default = {
    cpu    = 200
    memory = 256
  }
}

# job.nomad.tpl
resources {
  cpu    = ${task_resources.cpu}
  memory = ${task_resources.memory}
}
```

#### 環境特定資源配置

```hcl
# 使用 Terraform locals 根據環境調整
locals {
  resource_config = {
    dev = {
      cpu    = 100
      memory = 128
    }
    sit = {
      cpu    = 300  
      memory = 512
    }
    prod = {
      cpu    = 1000
      memory = 1024
    }
  }
}

# 在 Job 中使用
resources {
  cpu    = ${resource_config[var.environment].cpu}
  memory = ${resource_config[var.environment].memory}
}
```

## 部署策略

### Update Block 更新策略

Update block 控制 Job 的更新行為，防止出現多個 pending 實例和管理版本切換：

```hcl
job "http-api-gateway" {
  # 添加更新策略
  update {
    max_parallel     = 1      # 同時更新的實例數
    min_healthy_time = "30s"  # 最小健康時間
    healthy_deadline = "5m"   # 健康檢查超時
    auto_revert      = true   # 失敗時自動回滾
    canary           = 0      # 金絲雀部署實例數
  }
  
  group "gateway" {
    # group 配置...
  }
}
```

**主要參數說明**：
- `max_parallel` - 同時更新的實例數量
- `min_healthy_time` - 實例健康運行的最小時間
- `healthy_deadline` - 健康檢查的最大等待時間  
- `auto_revert` - 更新失敗時是否自動回滾
- `canary` - 金絲雀部署的實例數量


### 更新操作指令

```bash
# 檢查更新狀態
nomad job status http-api-gateway

# 手動推廣金絲雀
nomad job promote http-api-gateway

# 手動回滾到上一版本
nomad job revert http-api-gateway 0
```

## 環境變數

### 動態環境變數

使用 Nomad 內建變數：

```hcl
env {
  CONSUL_HTTP_ADDR = "http://${attr.unique.network.ip-address}:8500"
  CONSUL_GRPC_ADDR = "http://${attr.unique.network.ip-address}:8502"
  NOMAD_IP_PORT    = "${NOMAD_IP_api}:${NOMAD_PORT_api}"
}
```

### 常用 Nomad 變數

- `${NOMAD_ALLOC_DIR}` - 分配目錄
- `${NOMAD_IP_<port>}` - 端口綁定 IP
- `${NOMAD_PORT_<port>}` - 分配的端口號
- `${attr.unique.network.ip-address}` - 節點 IP 地址
- `${node.unique.name}` - 節點唯一名稱

## Terraform 模板變數

### 變數插值

在 HCL 文件中使用 Terraform 變數：

```hcl
job "http-api-gateway" {
  group "gateway" {
    count = ${gateway_count}
  }
}

constraint {
  value = "${allowed_nodes}"
}

config {
  image = "${consul_image}"
}
```

### 常用模板變數

- `${gateway_count}` - Gateway 實例數量
- `${allowed_nodes}` - 允許部署的節點列表
- `${consul_image}` - Consul 容器映像
- `${envoy_image}` - Envoy 代理映像

## 故障排除

### 常見問題

1. **任務無法調度**
   - 檢查約束條件
   - 確認節點資源充足
   - 驗證映像可用性

2. **服務無法啟動**
   - 檢查端口衝突
   - 驗證環境變數
   - 查看任務日誌

3. **CSI 卷掛載失敗**
   - 確認 CSI 插件運行正常
   - 檢查卷配置
   - 驗證權限設置

### 調試命令

```bash
# 查看 Job 狀態
nomad job status <job-name>

# 查看分配詳情
nomad alloc status <alloc-id>

# 查看任務日誌
nomad alloc logs <alloc-id> <task-name>

# 重啟 Job
nomad job restart <job-name>
```

## 總結

本文檔涵蓋了基於現有 Job 配置的 Nomad Job 編寫要點，包括：

- 不同類型的 Job 配置
- 約束條件和部署策略
- 網絡和服務發現
- 存儲卷和 CSI 插件
- 生命週期管理
- Terraform 集成

遵循這些模式和最佳實踐，可以有效地創建和管理 Nomad Jobs。