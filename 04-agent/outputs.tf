# ==============================================================================
# Outputs for validate.sh
# ==============================================================================

output "task_arn" { value = aws_datasync_task.smb.arn }
output "agent_arn" { value = aws_datasync_agent.agent.arn }
