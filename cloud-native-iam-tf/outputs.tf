output "state_bucket_name" {
  value       = var.state_bucket_name
  description = "tfstate 專用 S3 bucket 名稱（無論是否由此模組建立）。"
}

output "state_bucket_arn" {
  value       = var.create_state_bucket ? aws_s3_bucket.tf_state[0].arn : null
  description = "tfstate 專用 S3 bucket ARN；若未由此模組建立則為 null。"
}

output "secrets_writer_role_arn" {
  value       = aws_iam_role.secrets_writer.arn
  description = "Secrets Writer IAM Role ARN。"
}

output "secrets_writer_policy_arn" {
  value       = aws_iam_policy.secrets_writer.arn
  description = "Secrets Writer IAM Policy ARN。"
}

output "jenkins_deploy_role_arn" {
  value       = aws_iam_role.jenkins_deploy.arn
  description = "Jenkins Deploy IAM Role ARN。"
}

output "jenkins_policy_arn" {
  value       = aws_iam_policy.jenkins_policy.arn
  description = "Jenkins Deploy IAM Policy ARN。"
}

output "jenkins_user_name" {
  value       = local.create_jenkins_user ? aws_iam_user.jenkins[0].name : null
  description = "Jenkins IAM User 名稱；若未建立則為 null。"
}

output "jenkins_access_key_id" {
  value       = local.create_jenkins_user ? aws_iam_access_key.jenkins[0].id : null
  description = "Jenkins IAM Access Key ID（敏感）。"
  sensitive   = true
}

output "jenkins_access_key_secret" {
  value       = local.create_jenkins_user ? aws_iam_access_key.jenkins[0].secret : null
  description = "Jenkins IAM Access Key Secret（敏感）。"
  sensitive   = true
}

output "writer_user_name" {
  value       = local.create_writer_user ? aws_iam_user.writer[0].name : null
  description = "Secrets Writer IAM User 名稱；若未建立則為 null。"
}

output "writer_access_key_id" {
  value       = local.create_writer_user ? aws_iam_access_key.writer[0].id : null
  description = "Secrets Writer IAM Access Key ID（敏感）。"
  sensitive   = true
}

output "writer_access_key_secret" {
  value       = local.create_writer_user ? aws_iam_access_key.writer[0].secret : null
  description = "Secrets Writer IAM Access Key Secret（敏感）。"
  sensitive   = true
}

output "secret_arns" {
  value       = local.secret_arns
  description = "三組 Secrets Manager ARN 前綴。"
}
