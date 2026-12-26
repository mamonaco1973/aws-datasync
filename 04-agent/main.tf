# ==============================================================================
# Providers
#
# default_tags puts the lab's name on everything, including what the mini-AD
# module makes. The leftover check in destroy.sh depends on it.
# ==============================================================================

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"

  default_tags {
    tags = { Lab = "aws-datasync" }
  }
}

# ==============================================================================
# Earlier phases
# ==============================================================================

data "terraform_remote_state" "directory" {
  backend = "local"
  config  = { path = "${path.module}/../01-directory/terraform.tfstate" }
}

data "terraform_remote_state" "servers" {
  backend = "local"
  config  = { path = "${path.module}/../02-servers/terraform.tfstate" }
}

data "terraform_remote_state" "datasync" {
  backend = "local"
  config  = { path = "${path.module}/../03-datasync/terraform.tfstate" }
}
