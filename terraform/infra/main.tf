terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    region       = "us-east-2"
    key          = "infra/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

variable "environment" {
  description = "Target environment for the infrastructure deployment."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "production"], var.environment)
    error_message = "Environment must be dev, staging, or production."
  }
}

locals {
  environments = {
    dev        = { account_id = "270908226594", cidr = "10.41.0.0/16" }
    staging    = { account_id = "275685531385", cidr = "10.50.0.0/16" }
    production = { account_id = "157005429209", cidr = "10.60.0.0/16" }
  }

  target = local.environments[var.environment]
  name   = "px114-${var.environment}"
  azs    = slice(sort(data.aws_availability_zones.regional.names), 0, 2)
}

provider "aws" {
  region              = "us-east-2"
  allowed_account_ids = [local.target.account_id]

  default_tags {
    tags = {
      Project     = "PX-114"
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}

data "aws_availability_zones" "regional" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.6.1"

  name            = local.name
  cidr            = local.target.cidr
  azs             = local.azs
  public_subnets  = [for index, zone in local.azs : cidrsubnet(local.target.cidr, 4, index)]
  private_subnets = [for index, zone in local.azs : cidrsubnet(local.target.cidr, 4, index + 8)]

  enable_nat_gateway = true
  single_nat_gateway = true

  manage_default_network_acl    = false
  manage_default_route_table    = false
  manage_default_security_group = false

  public_subnet_tags  = { "kubernetes.io/role/elb" = "1" }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = "1" }
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "vpc_cidr" {
  value = local.target.cidr
}
