# ==============================================================================
# Amazon EFS: the one copy of the data
#
# The gateway mounts it and shares it over SMB. DataSync reads it both ways:
# straight from here, and through the share.
# ==============================================================================

resource "aws_security_group" "efs" {
  name        = "datasync-efs-sg"
  description = "NFS from inside the VPC"
  vpc_id      = local.dir.vpc_id
  tags        = { Name = "datasync-efs-sg" }

  ingress {
    description = "NFS"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = [local.dir.vpc_cidr]
  }
}

resource "aws_efs_file_system" "data" {
  creation_token = "datasync-efs"
  encrypted      = true
  tags           = { Name = "datasync-efs" }
}

resource "aws_efs_mount_target" "vm" {
  file_system_id  = aws_efs_file_system.data.id
  subnet_id       = local.dir.vm_subnet_id
  security_groups = [aws_security_group.efs.id]
}
