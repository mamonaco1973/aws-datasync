# ==============================================================================
# The "data is ready" flag
#
# The gateway sets it to "ready <instance ID>" at the end of its first boot.
# Terraform owns it, so a destroy removes it.
# ==============================================================================

resource "aws_ssm_parameter" "ready" {
  name  = "/datasync/efs-ready"
  type  = "String"
  value = "pending"

  lifecycle {
    ignore_changes = [value]
  }
}
