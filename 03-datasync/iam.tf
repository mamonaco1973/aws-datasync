# ==============================================================================
# The role DataSync assumes to reach the bucket
#
# The source has no role: DataSync mounts EFS over the network, and the agent
# signs in to the share.
# ==============================================================================

data "aws_caller_identity" "current" {}

resource "aws_iam_role" "s3" {
  name = "datasync-s3-${random_id.suffix.hex}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "datasync.amazonaws.com" }
      Action    = "sts:AssumeRole"
      # Only for tasks in this account.
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "s3" {
  name = "bucket-access"
  role = aws_iam_role.s3.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetBucketLocation",
          "s3:ListBucket",
          "s3:ListBucketMultipartUploads",
        ]
        Resource = aws_s3_bucket.dest.arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:AbortMultipartUpload",
          "s3:DeleteObject",
          "s3:GetObject",
          "s3:GetObjectTagging",
          "s3:ListMultipartUploadParts",
          "s3:PutObject",
          "s3:PutObjectTagging",
        ]
        Resource = "${aws_s3_bucket.dest.arn}/*"
      },
    ]
  })
}

# DataSync tests its access when a task is created, and a new role takes a
# few seconds to work everywhere in AWS. Too early, and the test is refused.
resource "time_sleep" "role_ready" {
  create_duration = "30s"
  depends_on      = [aws_iam_role_policy.s3]
}
