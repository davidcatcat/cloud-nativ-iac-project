resource "aws_s3_bucket" "tf_state" {
  count = var.create_state_bucket ? 1 : 0

  bucket        = var.state_bucket_name
  force_destroy = var.state_bucket_force_destroy

  tags = local.common_tags
}

data "aws_iam_policy_document" "tf_state" {
  count = var.create_state_bucket ? 1 : 0

  statement {
    sid    = "AllowTeamAccess"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = local.state_bucket_principals
    }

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
}

resource "aws_s3_bucket_policy" "tf_state" {
  count = var.create_state_bucket ? 1 : 0

  bucket = aws_s3_bucket.tf_state[0].id
  policy = data.aws_iam_policy_document.tf_state[0].json
}

resource "aws_s3_bucket_versioning" "tf_state" {
  count = var.create_state_bucket ? 1 : 0

  bucket = aws_s3_bucket.tf_state[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tf_state" {
  count = var.create_state_bucket ? 1 : 0

  bucket = aws_s3_bucket.tf_state[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tf_state" {
  count = var.create_state_bucket ? 1 : 0

  bucket = aws_s3_bucket.tf_state[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "tf_state" {
  count = var.create_state_bucket ? 1 : 0

  bucket = aws_s3_bucket.tf_state[0].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}
