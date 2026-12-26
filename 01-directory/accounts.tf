# ==============================================================================
# Passwords
#
# Admin joins the gateway to the domain. jsmith owns sample files.
# svc-datasync is what the agent signs in to the share with: a plain domain
# user, because reading files needs no admin rights.
#
# recovery_window_in_days = 0 lets a rebuild reuse the names right away.
# ==============================================================================

locals {
  accounts = {
    admin        = "Admin"
    jsmith       = "jsmith"
    svc-datasync = "svc-datasync"
  }
}

# A letter first: the mini-AD module refuses a password that starts with "-".
resource "random_password" "account" {
  for_each         = local.accounts
  length           = 23
  override_special = "_-"
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
}

resource "aws_secretsmanager_secret" "account" {
  for_each                = local.accounts
  name                    = "datasync/${each.key}"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "account" {
  for_each  = local.accounts
  secret_id = aws_secretsmanager_secret.account[each.key].id
  secret_string = jsonencode({
    username = "${var.netbios}\\${each.value}"
    password = "P${random_password.account[each.key].result}"
  })
}
