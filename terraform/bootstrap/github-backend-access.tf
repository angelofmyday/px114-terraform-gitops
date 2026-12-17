locals {
  state_object_arn = "${aws_s3_bucket.state.arn}/infra/terraform.tfstate"
  plan_objects_arn = "${aws_s3_bucket.state.arn}/plans/*"
}

data "aws_iam_policy_document" "github_backend" {
  for_each = local.github_environments

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "AccessTerraformState"
    actions   = each.key == "production-plan" ? ["s3:GetObject"] : ["s3:GetObject", "s3:PutObject"]
    resources = [local.state_object_arn]
  }

  statement {
    sid       = "ManageTerraformLock"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_object_arn}.tflock"]
  }

  dynamic "statement" {
    for_each = var.environment == "production" ? [each.key] : []

    content {
      sid       = "AccessSavedPlans"
      actions   = statement.value == "production-plan" ? ["s3:PutObject"] : ["s3:GetObject"]
      resources = [local.plan_objects_arn]
    }
  }
}

resource "aws_iam_role_policy" "github_backend" {
  for_each = local.github_environments
  name     = "px114-terraform-backend"
  role     = aws_iam_role.github[each.key].name
  policy   = data.aws_iam_policy_document.github_backend[each.key].json
}
