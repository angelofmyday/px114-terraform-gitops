locals {
  promotion_gate_enabled = contains(["dev", "staging"], var.environment)
  promotion_gate_name    = "px116-${var.environment}-promotion-gate"
  promotion_gate_arn     = "arn:aws:codebuild:us-east-2:${local.target.account_id}:project/${local.promotion_gate_name}"
}

resource "aws_security_group" "promotion_gate" {
  count = local.promotion_gate_enabled ? 1 : 0

  name        = local.promotion_gate_name
  description = "Network access for the PX-116 promotion gate"
  vpc_id      = module.vpc.vpc_id
}

resource "aws_vpc_security_group_egress_rule" "promotion_gate_https" {
  count = local.promotion_gate_enabled ? 1 : 0

  security_group_id = aws_security_group.promotion_gate[0].id
  description       = "HTTPS to EKS, AWS service APIs and the kubectl download"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "eks_from_promotion_gate" {
  count = local.promotion_gate_enabled ? 1 : 0

  security_group_id            = module.eks.cluster_security_group_id
  referenced_security_group_id = aws_security_group.promotion_gate[0].id
  description                  = "Private Kubernetes API access from the PX-116 gate"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_iam_role" "promotion_gate_build" {
  count = local.promotion_gate_enabled ? 1 : 0

  name = "${local.promotion_gate_name}-build"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "codebuild.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = {
          "aws:SourceAccount" = local.target.account_id
          "aws:SourceArn"     = local.promotion_gate_arn
        }
      }
    }]
  })
}

resource "aws_eks_access_entry" "promotion_gate" {
  count = local.promotion_gate_enabled ? 1 : 0

  cluster_name      = module.eks.cluster_name
  principal_arn     = aws_iam_role.promotion_gate_build[0].arn
  type              = "STANDARD"
  kubernetes_groups = ["px116-promotion-gate"]
}

resource "aws_cloudwatch_log_group" "promotion_gate" {
  count = local.promotion_gate_enabled ? 1 : 0

  name              = "/aws/codebuild/${local.promotion_gate_name}"
  retention_in_days = 7
}

resource "aws_iam_role_policy" "promotion_gate_build" {
  count = local.promotion_gate_enabled ? 1 : 0

  name = "promotion-gate-build"
  role = aws_iam_role.promotion_gate_build[0].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DescribeDeploymentCluster"
        Effect   = "Allow"
        Action   = "eks:DescribeCluster"
        Resource = module.eks.cluster_arn
      },
      {
        Sid      = "WriteBuildLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:us-east-2:${local.target.account_id}:log-group:${aws_cloudwatch_log_group.promotion_gate[0].name}:log-stream:*"
      },
      {
        Sid    = "DescribeVpcResources"
        Effect = "Allow"
        Action = [
          "ec2:DescribeDhcpOptions",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeSubnets",
          "ec2:DescribeVpcs"
        ]
        Resource = "*"
      },
      {
        Sid    = "CreateBuildNetworkInterface"
        Effect = "Allow"
        Action = "ec2:CreateNetworkInterface"
        Resource = concat(
          [for subnet in module.vpc.private_subnets : "arn:aws:ec2:us-east-2:${local.target.account_id}:subnet/${subnet}"],
          [
            "arn:aws:ec2:us-east-2:${local.target.account_id}:network-interface/*",
            "arn:aws:ec2:us-east-2:${local.target.account_id}:security-group/${aws_security_group.promotion_gate[0].id}"
          ]
        )
      },
      {
        Sid      = "DeleteBuildNetworkInterface"
        Effect   = "Allow"
        Action   = "ec2:DeleteNetworkInterface"
        Resource = "*"
        Condition = {
          StringEqualsIfExists = { "aws:RequestedRegion" = "us-east-2" }
          ArnEqualsIfExists = {
            "ec2:Vpc" = "arn:aws:ec2:us-east-2:${local.target.account_id}:vpc/${module.vpc.vpc_id}"
          }
        }
      },
      {
        Sid      = "AttachBuildNetworkInterface"
        Effect   = "Allow"
        Action   = "ec2:CreateNetworkInterfacePermission"
        Resource = "arn:aws:ec2:us-east-2:${local.target.account_id}:network-interface/*"
        Condition = {
          StringEquals = { "ec2:AuthorizedService" = "codebuild.amazonaws.com" }
          ArnEquals = {
            "ec2:Subnet" = [for subnet in module.vpc.private_subnets : "arn:aws:ec2:us-east-2:${local.target.account_id}:subnet/${subnet}"]
          }
        }
      }
    ]
  })
}

resource "aws_codebuild_project" "promotion_gate" {
  count = local.promotion_gate_enabled ? 1 : 0

  name                   = local.promotion_gate_name
  description            = "Verify a released investment-app image and trade read"
  service_role           = aws_iam_role.promotion_gate_build[0].arn
  build_timeout          = 15
  queued_timeout         = 10
  concurrent_build_limit = 1

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    compute_type                = "BUILD_GENERAL1_SMALL"
    image                       = "aws/codebuild/standard:7.0"
    type                        = "LINUX_CONTAINER"
    image_pull_credentials_type = "CODEBUILD"
    privileged_mode             = false
  }

  source {
    type = "NO_SOURCE"
    buildspec = yamlencode({
      version = 0.2
      env     = { shell = "bash" }
      phases = {
        build = {
          commands = [<<-BASH
            set -euo pipefail
            gate_dir=$(mktemp -d)
            trap 'rm -rf "$gate_dir"' EXIT

            kubectl_url=https://dl.k8s.io/release/v1.35.9/bin/linux/amd64/kubectl
            curl --fail --silent --show-error --location --retry 3 "$kubectl_url" -o "$gate_dir/kubectl"
            curl --fail --silent --show-error --location --retry 3 "$kubectl_url.sha256" -o "$gate_dir/kubectl.sha256"
            (cd "$gate_dir" && printf '%s  kubectl\n' "$(cat kubectl.sha256)" | sha256sum -c -)
            chmod 0755 "$gate_dir/kubectl"
            export PATH="$gate_dir:$PATH" KUBECONFIG="$gate_dir/kubeconfig"

            aws eks update-kubeconfig --region us-east-2 --name ${local.name} >/dev/null
            printf '%s' '${filebase64("${path.module}/scripts/check-environment.sh")}' |
              base64 --decode > "$gate_dir/check-environment.sh"
            bash "$gate_dir/check-environment.sh" "$EXPECTED_TAG" "$EXPECTED_DIGEST"
          BASH
          ]
        }
      }
    })
  }

  vpc_config {
    vpc_id             = module.vpc.vpc_id
    subnets            = module.vpc.private_subnets
    security_group_ids = [aws_security_group.promotion_gate[0].id]
  }

  logs_config {
    cloudwatch_logs {
      status     = "ENABLED"
      group_name = aws_cloudwatch_log_group.promotion_gate[0].name
    }
  }

  depends_on = [aws_iam_role_policy.promotion_gate_build]
}

output "promotion_gate_project_name" {
  value = try(aws_codebuild_project.promotion_gate[0].name, null)
}

resource "aws_iam_role" "promotion_gate_ci" {
  count = local.promotion_gate_enabled ? 1 : 0

  name = "${local.promotion_gate_name}-ci"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Federated = "arn:aws:iam::${local.target.account_id}:oidc-provider/token.actions.githubusercontent.com"
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:312school@132957932/projectx-26a-app-angelofmyday@1495857159:ref:refs/heads/main"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "promotion_gate_ci" {
  count = local.promotion_gate_enabled ? 1 : 0

  name = "start-and-observe-promotion-gate"
  role = aws_iam_role.promotion_gate_ci[0].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "StartFixedGate"
        Effect   = "Allow"
        Action   = "codebuild:StartBuild"
        Resource = local.promotion_gate_arn
        Condition = {
          Null = {
            "codebuild:source.buildspec" = "true"
          }
          "ForAllValues:StringEquals" = {
            "codebuild:environment.environmentVariables.name" = ["EXPECTED_TAG", "EXPECTED_DIGEST"]
          }
          StringEqualsIfExists = {
            "codebuild:environment.image"       = "aws/codebuild/standard:7.0"
            "codebuild:environment.computeType" = "BUILD_GENERAL1_SMALL"
            "codebuild:environment.type"        = "LINUX_CONTAINER"
          }
          BoolIfExists = {
            "codebuild:environment.privilegedMode" = "false"
          }
        }
      },
      {
        Sid      = "ObserveOrStopGate"
        Effect   = "Allow"
        Action   = ["codebuild:BatchGetBuilds", "codebuild:StopBuild"]
        Resource = local.promotion_gate_arn
      }
    ]
  })
}

output "promotion_gate_ci_role_arn" {
  value = try(aws_iam_role.promotion_gate_ci[0].arn, null)
}
