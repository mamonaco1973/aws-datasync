# ==============================================================================
# What the gateway may do
#
# Be managed by SSM, read the join password, and report that the data is
# ready. It also reads jsmith's password, so that validate.sh can look at
# the share as a Windows user would.
# ==============================================================================

resource "random_id" "suffix" {
  byte_length = 3
}

resource "aws_iam_role" "gateway" {
  name = "datasync-gateway-${random_id.suffix.hex}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "gateway" {
  name = "join-and-report"
  role = aws_iam_role.gateway.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "secretsmanager:GetSecretValue"
        Resource = [
          local.dir.secret_arns["admin"],
          local.dir.secret_arns["jsmith"],
        ]
      },
      {
        Effect   = "Allow"
        Action   = "ssm:PutParameter"
        Resource = aws_ssm_parameter.ready.arn
      },
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.gateway.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "gateway" {
  name = "datasync-gateway-${random_id.suffix.hex}"
  role = aws_iam_role.gateway.name
}
