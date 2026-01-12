variable "aws_region" {
  type        = string
  description = "AWS 區域。"
  default     = "ap-southeast-1"
}

variable "project_name" {
  type        = string
  description = "用於標記資源來源的專案名稱。"
  default     = "cloud-native-architecture"
}

variable "environment" {
  type        = string
  description = "部署環境，用於決定 KMS alias 後綴（prod 時不加後綴，其餘加 /<env>）。"
  default     = "prod"
}

variable "extra_tags" {
  type        = map(string)
  description = "額外補充在資源上的標籤。"
  default     = {}
}

variable "state_bucket_name" {
  type        = string
  description = "Terraform tfstate 專用 bucket 名稱。"
  default     = "terraform-tfstate-tcg-prod"
}

variable "create_state_bucket" {
  type        = bool
  description = "是否建立 tfstate 專用 bucket；若為 false，僅使用既有 bucket 名稱。"
  default     = true
}

variable "state_bucket_force_destroy" {
  type        = bool
  description = "刪除時是否強制清空 bucket（含所有版本/刪除標記）。"
  default     = true
}

variable "writer_trust_principal" {
  type        = string
  description = "Secrets Writer IAM Role 的受信任主體（AWS ARN）。"
}

variable "jenkins_trust_principal" {
  type        = string
  description = "Jenkins Deploy IAM Role 的受信任主體（AWS ARN）。"
}

variable "state_bucket_principals" {
  type        = list(string)
  description = "允許存取 tfstate bucket 的額外 Principal ARN 清單（為空時會預設使用 jenkins_trust_principal）。"
  default     = []
}

variable "jenkins_user_name" {
  type        = string
  description = "Jenkins 用的 IAM User 名稱；留空則不建立 User/Access Key。"
  default     = null
}

variable "writer_user_name" {
  type        = string
  description = "Secrets Writer 用的 IAM User 名稱；留空則不建立 User/Access Key。"
  default     = null
}

variable "source_ips" {
  type        = list(string)
  description = "允許存取 Secrets 的來源 IP 清單（CIDR）。"
  default     = []
}

variable "source_vpc" {
  type        = string
  description = "允許存取 Secrets 的來源 VPC ID。留空則不套用此條件。"
  default     = null
}
