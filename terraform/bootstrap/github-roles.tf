locals {
  github_oidc_provider_arn = var.environment == "dev" ? data.aws_iam_openid_connect_provider.existing[0].arn : aws_iam_openid_connect_provider.github[0].arn

  github_environments = var.environment == "production" ? toset([
    "production-plan",
    "production",
  ]) : toset([var.environment])
}

data "aws_iam_policy_document" "github_trust" {
  for_each = local.github_environments

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["${local.github_subject_prefix}:environment:${each.key}"]
    }
  }
}

resource "aws_iam_role" "github" {
  for_each           = local.github_environments
  name               = "px114-terraform-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.github_trust[each.key].json
}

output "github_role_arns" {
  value = { for environment, role in aws_iam_role.github : environment => role.arn }
}
