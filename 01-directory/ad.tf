# ==============================================================================
# Active Directory
#
# A Samba domain controller on one small instance. The module returns only
# when the domain is ready and the VPC's DNS points at it.
# ==============================================================================

module "mini_ad" {
  source = "github.com/mamonaco1973/module-aws-mini-ad"

  netbios      = var.netbios
  realm        = var.realm
  dns_zone     = var.dns_zone
  user_base_dn = var.user_base_dn

  vpc_id    = aws_vpc.lab.id
  subnet_id = aws_subnet.ad.id

  ad_admin_password = "P${random_password.account["admin"].result}"
  users_json = templatefile("${path.module}/scripts/users.json.template", {
    DNS_ZONE        = var.dns_zone
    NETBIOS         = var.netbios
    USER_BASE_DN    = var.user_base_dn
    jsmith_password = "P${random_password.account["jsmith"].result}"
    svc_password    = "P${random_password.account["svc-datasync"].result}"
  })

  # The controller installs its packages through NAT.
  depends_on = [aws_nat_gateway.lab, aws_route_table_association.ad]
}
