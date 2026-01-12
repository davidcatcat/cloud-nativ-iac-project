resource "aws_iam_user" "jenkins" {
  count = local.create_jenkins_user ? 1 : 0

  name = local.jenkins_user_name

  tags = local.common_tags
}

resource "aws_iam_user_policy_attachment" "jenkins" {
  count = local.create_jenkins_user ? 1 : 0

  user       = aws_iam_user.jenkins[0].name
  policy_arn = aws_iam_policy.jenkins_policy.arn
}

resource "aws_iam_access_key" "jenkins" {
  count = local.create_jenkins_user ? 1 : 0

  user = aws_iam_user.jenkins[0].name
}

resource "aws_iam_user" "writer" {
  count = local.create_writer_user ? 1 : 0

  name = local.writer_user_name

  tags = local.common_tags
}

resource "aws_iam_user_policy_attachment" "writer" {
  count = local.create_writer_user ? 1 : 0

  user       = aws_iam_user.writer[0].name
  policy_arn = aws_iam_policy.secrets_writer.arn
}

resource "aws_iam_access_key" "writer" {
  count = local.create_writer_user ? 1 : 0

  user = aws_iam_user.writer[0].name
}
