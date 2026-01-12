data "aws_iam_policy_document" "writer_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    effect  = "Allow"

    principals {
      type        = "AWS"
      identifiers = [var.writer_trust_principal]
    }
  }
}

resource "aws_iam_role" "secrets_writer" {
  name               = "${var.project_name}-secrets-writer"
  assume_role_policy = data.aws_iam_policy_document.writer_assume_role.json

  tags = local.common_tags
}

data "aws_iam_policy_document" "writer_policy" {
  statement {
    effect = "Allow"

    actions = [
      "secretsmanager:PutSecretValue",
      "secretsmanager:UpdateSecret",
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
      "secretsmanager:GetResourcePolicy",
    ]

    resources = local.secret_arns
  }

  statement {
    sid    = "KMSDecryptViaSM"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:DescribeKey"
    ]

    resources = [data.aws_kms_key.secrets.arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = [local.secrets_via_service]
    }
  }
}

resource "aws_iam_policy" "secrets_writer" {
  name        = "${var.project_name}-secrets-writer"
  description = "Write access to ard/token/{cloud-native,harbor,minio}"
  policy      = data.aws_iam_policy_document.writer_policy.json

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "secrets_writer" {
  role       = aws_iam_role.secrets_writer.name
  policy_arn = aws_iam_policy.secrets_writer.arn
}

data "aws_iam_policy_document" "jenkins_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    effect  = "Allow"

    principals {
      type        = "AWS"
      identifiers = [var.jenkins_trust_principal]
    }
  }
}

resource "aws_iam_role" "jenkins_deploy" {
  name               = "${var.project_name}-jenkins-deploy"
  assume_role_policy = data.aws_iam_policy_document.jenkins_assume_role.json

  tags = local.common_tags
}

data "aws_iam_policy_document" "jenkins_policy" {
  statement {
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
    ]

    resources = [
      "arn:aws:s3:::${var.state_bucket_name}",
      "arn:aws:s3:::${var.state_bucket_name}/*",
    ]
  }

  dynamic "statement" {
    for_each = length(var.source_ips) > 0 ? [true] : []

    content {
      effect = "Allow"

      actions = [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret",
      ]

      resources = local.secret_arns

      condition {
        test     = "IpAddress"
        variable = "aws:SourceIp"
        values   = var.source_ips
      }
    }
  }

  dynamic "statement" {
    for_each = var.source_vpc != null ? [true] : []

    content {
      effect = "Allow"

      actions = [
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret",
      ]

      resources = local.secret_arns

      condition {
        test     = "StringEquals"
        variable = "aws:SourceVpc"
        values   = [var.source_vpc]
      }
    }
  }

  statement {
    sid    = "KMSDecryptViaSM"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
    ]

    resources = [data.aws_kms_key.secrets.arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = [local.secrets_via_service]
    }
  }
}

resource "aws_iam_policy" "jenkins_policy" {
  name        = "${var.project_name}-jenkins-deploy"
  description = "Access to tfstate bucket and read-only secrets for Jenkins deployments"
  policy      = data.aws_iam_policy_document.jenkins_policy.json

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "jenkins_policy" {
  role       = aws_iam_role.jenkins_deploy.name
  policy_arn = aws_iam_policy.jenkins_policy.arn
}
