data "aws_kms_alias" "secrets" {
  name = "alias/asm/secrets-manager-kms${local.env_suffix}"
}

data "aws_kms_key" "secrets" {
  key_id = data.aws_kms_alias.secrets.target_key_id
}
