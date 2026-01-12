provider "aws" {
  region = var.aws_region
}

locals {
  common_tags = merge(
    { Project = var.project_name },
    var.extra_tags,
  )

  env_suffix = var.environment == "prod" ? "" : "/${var.environment}"

  create_jenkins_user = length(trimspace(coalesce(var.jenkins_user_name, ""))) > 0
  jenkins_user_name   = trimspace(coalesce(var.jenkins_user_name, ""))
  create_writer_user  = length(trimspace(coalesce(var.writer_user_name, ""))) > 0
  writer_user_name    = trimspace(coalesce(var.writer_user_name, ""))

  state_bucket_principals = length(var.state_bucket_principals) > 0 ? var.state_bucket_principals : compact([var.jenkins_trust_principal])

  secret_arns = [
    "arn:aws:secretsmanager:*:*:secret:ard/token/cloud-native*",
    "arn:aws:secretsmanager:*:*:secret:ard/token/harbor*",
    "arn:aws:secretsmanager:*:*:secret:ard/token/minio*",
  ]

  secrets_via_service = "secretsmanager.${var.aws_region}.amazonaws.com"
}
