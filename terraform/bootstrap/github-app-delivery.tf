locals {
  app_subject_prefix = "repo:312school@132957932/projectx-26a-app-angelofmyday@1495857159"

  app_branches = [
    "feature/px-109",
    "engineer/angelofmyday-px113",
    "feature/px-115",
    "main",
  ]
}

resource "aws_ecr_repository" "shared" {
  count                = var.environment == "dev" ? 1 : 0
  name                 = "investment-app"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Project = "PX-115"
  }
}

resource "aws_iam_role" "app_delivery" {
  count = var.environment == "dev" ? 1 : 0
  name  = "px115-app-delivery"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRoleWithWebIdentity"
      Principal = {
        Federated = local.github_oidc_provider_arn
      }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
          "${local.oidc_host}:sub" = [
            for branch in local.app_branches :
            "${local.app_subject_prefix}:ref:refs/heads/${branch}"
          ]
        }
      }
    }]
  })

  tags = {
    Project = "PX-115"
  }
}

resource "aws_iam_role_policy" "app_delivery" {
  count = var.environment == "dev" ? 1 : 0
  name  = "px115-ecr-publish"
  role  = aws_iam_role.app_delivery[0].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories"
        ]
        Resource = aws_ecr_repository.shared[0].arn
      }
    ]
  })
}

resource "aws_ecr_repository_policy" "shared" {
  count      = var.environment == "dev" ? 1 : 0
  repository = aws_ecr_repository.shared[0].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "AllowCrossAccountNodePull"
      Effect = "Allow"
      Principal = {
        AWS = [
          for env in ["staging", "production"] :
          "arn:aws:iam::${local.account_ids[env]}:root"
        ]
      }
      Condition = {
        ArnEquals = {
          "aws:PrincipalArn" = [
            for env in ["staging", "production"] :
            "arn:aws:iam::${local.account_ids[env]}:role/px114-${env}-eks-node"
          ]
        }
      }
      Action = [
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer",
        "ecr:BatchCheckLayerAvailability"
      ]
    }]
  })
}

output "app_delivery_role_arn" {
  value = try(aws_iam_role.app_delivery[0].arn, null)
}

output "shared_ecr_repository_url" {
  value = try(aws_ecr_repository.shared[0].repository_url, null)
}
