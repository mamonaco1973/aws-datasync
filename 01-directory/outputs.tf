# ==============================================================================
# Outputs for the later phases
# ==============================================================================

output "vpc_id" { value = aws_vpc.lab.id }
output "vpc_cidr" { value = aws_vpc.lab.cidr_block }
output "vm_subnet_id" { value = aws_subnet.vm.id }
output "vm_subnet_arn" { value = aws_subnet.vm.arn }
output "ad_subnet_id" { value = aws_subnet.ad.id }
output "dns_zone" { value = var.dns_zone }
output "realm" { value = var.realm }
output "netbios" { value = var.netbios }

output "secret_arns" {
  value = { for k, s in aws_secretsmanager_secret.account : k => s.arn }
}
