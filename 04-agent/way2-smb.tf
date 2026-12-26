# ==============================================================================
# Way 2: through the agent, SMB to S3
#
# The same files, but seen as an SMB client sees them. The password ends up
# in the Terraform state, which is local and never committed.
# ==============================================================================

data "aws_secretsmanager_secret_version" "smb" {
  secret_id = local.dir.secret_arns["svc-datasync"]
}

resource "aws_datasync_location_smb" "source" {
  agent_arns      = [aws_datasync_agent.agent.arn]
  server_hostname = local.srv.gateway_ip
  subdirectory    = "/projects/" # the share's name, not a path on disk
  domain          = local.dir.netbios
  user            = "svc-datasync"
  password        = jsondecode(data.aws_secretsmanager_secret_version.smb.secret_string).password

  mount_options {
    version = "SMB3"
  }

  tags = { Name = "datasync-smb-source" }
}

resource "aws_datasync_location_s3" "smb" {
  s3_bucket_arn = local.ds.bucket_arn
  subdirectory  = "/smb"
  s3_config {
    bucket_access_role_arn = local.ds.role_arn
  }
  tags = { Name = "datasync-s3-smb" }
}

resource "aws_datasync_task" "smb" {
  name                     = "datasync-smb-to-s3"
  source_location_arn      = aws_datasync_location_smb.source.arn
  destination_location_arn = aws_datasync_location_s3.smb.arn
  cloudwatch_log_group_arn = "${local.ds.log_group_arn}:*"

  options {
    transfer_mode          = "CHANGED"                # skip what S3 already has
    verify_mode            = "ONLY_FILES_TRANSFERRED" # checksum what was copied
    preserve_deleted_files = "REMOVE"                 # deletions reach S3 too
    overwrite_mode         = "ALWAYS"
    log_level              = "TRANSFER" # one log line per file

    # An SMB client sees no UIDs or modes, and S3 has no place for an ACL.
    uid                            = "NONE"
    gid                            = "NONE"
    posix_permissions              = "NONE"
    security_descriptor_copy_flags = "NONE"
    mtime                          = "PRESERVE"
    atime                          = "BEST_EFFORT"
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
      s3_bucket_arn          = local.ds.bucket_arn
      bucket_access_role_arn = local.ds.role_arn
      subdirectory           = "reports/smb/" # as AWS stores it
    }
  }
}
