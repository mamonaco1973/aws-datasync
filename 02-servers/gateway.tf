# ==============================================================================
# The Samba gateway
#
# Stands in for a file server outside AWS: DataSync can only reach what it
# shares over SMB. No SSH; administration is through SSM.
# ==============================================================================

locals {
  dir = data.terraform_remote_state.directory.outputs
}

data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_security_group" "gateway" {
  name        = "datasync-gateway-sg"
  description = "SMB from inside the VPC"
  vpc_id      = local.dir.vpc_id
  tags        = { Name = "datasync-gateway-sg" }

  ingress {
    description = "SMB"
    from_port   = 445
    to_port     = 445
    protocol    = "tcp"
    cidr_blocks = [local.dir.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "gateway" {
  ami                    = data.aws_ssm_parameter.ubuntu.insecure_value
  instance_type          = "t3.medium"
  subnet_id              = local.dir.vm_subnet_id
  vpc_security_group_ids = [aws_security_group.gateway.id]
  iam_instance_profile   = aws_iam_instance_profile.gateway.name

  metadata_options {
    http_tokens = "required"
  }

  user_data = templatefile("${path.module}/scripts/userdata.sh", {
    admin_secret = "datasync/admin"
    domain_fqdn  = local.dir.dns_zone
    netbios      = local.dir.netbios
    realm        = local.dir.realm
    force_group  = "mcloud-users"
    efs_id       = aws_efs_file_system.data.id
    efs_ip       = aws_efs_mount_target.vm.ip_address
    ready_param  = aws_ssm_parameter.ready.name
  })

  # The script only runs on a first boot, so a changed one needs a new server.
  user_data_replace_on_change = true

  # A new Ubuntu image must not replace a working server on a rerun.
  lifecycle {
    ignore_changes = [ami]
  }

  # default_tags does not reach the disks.
  volume_tags = { Lab = "aws-datasync" }

  tags = { Name = "datasync-gateway" }

  # The join needs the secret, and the first mount needs a mount target.
  depends_on = [
    aws_efs_mount_target.vm,
    aws_iam_role_policy.gateway,
    aws_iam_role_policy_attachment.ssm,
  ]
}
