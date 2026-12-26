# ==============================================================================
# Task logs
#
# DataSync writes here as a service, so the permission is a policy on the log
# group and not part of the role.
# ==============================================================================

resource "aws_cloudwatch_log_group" "tasks" {
  name              = "/datasync/lab"
  retention_in_days = 7
}

resource "aws_cloudwatch_log_resource_policy" "tasks" {
  policy_name = "datasync-lab-logs"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "datasync.amazonaws.com" }
      Action    = ["logs:PutLogEvents", "logs:CreateLogStream"]
      Resource  = "${aws_cloudwatch_log_group.tasks.arn}:*"
    }]
  })
}
