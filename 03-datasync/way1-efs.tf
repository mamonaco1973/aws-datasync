# ==============================================================================
# Way 1: agentless, EFS to S3
#
# DataSync puts network interfaces of its own in the subnet and mounts EFS
# itself. There is no server to run.
# ==============================================================================

locals {
  dir = data.terraform_remote_state.directory.outputs
  srv = data.terraform_remote_state.servers.outputs
}

resource "aws_security_group" "eni" {
  name        = "datasync-eni-sg"
  description = "DataSync interfaces, outbound only"
  vpc_id      = local.dir.vpc_id
  tags        = { Name = "datasync-eni-sg" }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_datasync_location_efs" "source" {
  efs_file_system_arn   = local.srv.efs_arn
  subdirectory          = "/projects"
  in_transit_encryption = "TLS1_2"

  ec2_config {
    subnet_arn          = local.dir.vm_subnet_arn
    security_group_arns = [aws_security_group.eni.arn]
  }

  tags = { Name = "datasync-efs-source" }
}

resource "aws_datasync_location_s3" "efs" {
  s3_bucket_arn = aws_s3_bucket.dest.arn
  subdirectory  = "/efs"
  s3_config {
    bucket_access_role_arn = aws_iam_role.s3.arn
  }
  tags       = { Name = "datasync-s3-efs" }
  depends_on = [aws_iam_role_policy.s3]
}

resource "aws_datasync_task" "efs" {
  name                     = "datasync-efs-to-s3"
  source_location_arn      = aws_datasync_location_efs.source.arn
  destination_location_arn = aws_datasync_location_s3.efs.arn
  cloudwatch_log_group_arn = "${aws_cloudwatch_log_group.tasks.arn}:*"

  options {
    transfer_mode          = "CHANGED"                # skip what S3 already has
    verify_mode            = "ONLY_FILES_TRANSFERRED" # checksum what was copied
    preserve_deleted_files = "REMOVE"                 # deletions reach S3 too
    overwrite_mode         = "ALWAYS"
    log_level              = "TRANSFER" # one log line per file

    # Stored as S3 user metadata.
    uid               = "INT_VALUE"
    gid               = "INT_VALUE"
    posix_permissions = "PRESERVE"
    mtime             = "PRESERVE"
    atime             = "BEST_EFFORT"
  }

  # Git's own history is not worth paying to copy.
  excludes {
    filter_type = "SIMPLE_PATTERN"
    value       = "*/.git"
  }

  # Hourly is the fastest DataSync allows. Off, so that a scheduled run
  # cannot start in the middle of validate.sh.
  schedule {
    schedule_expression = "rate(1 hour)"
    status              = "DISABLED"
  }

  task_report_config {
    output_type          = "STANDARD"
    report_level         = "SUCCESSES_AND_ERRORS"
    s3_object_versioning = "INCLUDE"

    # AWS returns this empty; leaving it out makes every plan show a change.
    report_overrides {}

    s3_destination {
      s3_bucket_arn          = aws_s3_bucket.dest.arn
      bucket_access_role_arn = aws_iam_role.s3.arn
      subdirectory           = "reports/efs/" # as AWS stores it
    }
  }

  depends_on = [aws_cloudwatch_log_resource_policy.tasks]
}
