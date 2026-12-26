# ==============================================================================
# Outputs for the later phases
# ==============================================================================

output "efs_arn" { value = aws_efs_file_system.data.arn }
output "gateway_id" { value = aws_instance.gateway.id }
output "gateway_ip" { value = aws_instance.gateway.private_ip }

# DataSync may only mount once this exists.
output "efs_mount_target_id" { value = aws_efs_mount_target.vm.id }
