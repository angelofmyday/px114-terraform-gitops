terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "local" {}
}

variable "environment" {
  description = "Target environment for bootstrap."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "production"], var.environment)
    error_message = "Environment must be dev, staging, or production."
  }
}

locals {
  account_ids = {
    dev        = "270908226594"
    staging    = "275685531385"
    production = "157005429209"
  }

  account_id = local.account_ids[var.environment]
  oidc_host  = "token.actions.githubusercontent.com"
  bucket     = "px114-tfstate-${var.environment}-${local.account_id}"
}

provider "aws" {
  region              = "us-east-2"
  allowed_account_ids = [local.account_id]

  dynamic "assume_role" {
    for_each = var.environment == "dev" ? [] : [local.account_id]

    content {
      role_arn     = "arn:aws:iam::${assume_role.value}:role/OrganizationAccountAccessRole"
      session_name = "px114-bootstrap"
    }
  }

  default_tags {
    tags = {
      Project     = "PX-114"
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}

data "aws_iam_openid_connect_provider" "existing" {
  count = var.environment == "dev" ? 1 : 0
  arn   = "arn:aws:iam::${local.account_id}:oidc-provider/${local.oidc_host}"
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.environment == "dev" ? 0 : 1
  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_s3_bucket" "state" {
  bucket = local.bucket
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}

output "github_oidc_provider_arn" {
  value = var.environment == "dev" ? data.aws_iam_openid_connect_provider.existing[0].arn : aws_iam_openid_connect_provider.github[0].arn
}
