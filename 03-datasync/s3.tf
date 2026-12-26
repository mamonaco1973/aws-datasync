# ==============================================================================
# The destination
#
# Way 1 writes under efs/, Way 2 under smb/, and the task reports go under
# reports/. Versioning keeps what a sync overwrites or deletes.
# ==============================================================================

resource "random_id" "suffix" {
  byte_length = 4
}

resource "aws_s3_bucket" "dest" {
  bucket        = "datasync-lab-${random_id.suffix.hex}"
  force_destroy = true
  tags          = { Name = "datasync-lab" }
}

resource "aws_s3_bucket_versioning" "dest" {
  bucket = aws_s3_bucket.dest.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "dest" {
  bucket                  = aws_s3_bucket.dest.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
