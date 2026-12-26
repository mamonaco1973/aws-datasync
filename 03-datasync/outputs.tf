# ==============================================================================
# Outputs for the agent phase and validate.sh
# ==============================================================================

output "bucket" { value = aws_s3_bucket.dest.bucket }
output "bucket_arn" { value = aws_s3_bucket.dest.arn }
output "role_arn" { value = aws_iam_role.s3.arn }
output "log_group" { value = aws_cloudwatch_log_group.tasks.name }
output "log_group_arn" { value = aws_cloudwatch_log_group.tasks.arn }
output "task_arn" { value = aws_datasync_task.efs.arn }
