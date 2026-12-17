locals {
  infra_name = "px114-${var.environment}"
  region     = "us-east-2"

  ec2_arn  = "arn:aws:ec2:${local.region}:${local.account_id}"
  eks_arn  = "arn:aws:eks:${local.region}:${local.account_id}"
  rds_arn  = "arn:aws:rds:${local.region}:${local.account_id}"
  logs_arn = "arn:aws:logs:${local.region}:${local.account_id}"

  eks_service_roles = [
    "arn:aws:iam::${local.account_id}:role/${local.infra_name}-eks-cluster",
    "arn:aws:iam::${local.account_id}:role/${local.infra_name}-eks-node",
  ]

  eks_managed_policies = [
    "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy",
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
  ]

  network_create_actions = [
    "ec2:AllocateAddress", "ec2:CreateInternetGateway", "ec2:CreateNatGateway",
    "ec2:CreateRouteTable", "ec2:CreateSecurityGroup",
    "ec2:CreateSubnet", "ec2:CreateVpc",
  ]

  network_resource_arns = [
    for kind in [
      "elastic-ip", "internet-gateway", "natgateway", "route-table",
      "security-group", "security-group-rule", "subnet", "vpc",
    ] : "${local.ec2_arn}:${kind}/*"
  ]

  network_parent_arns = [
    for kind in ["elastic-ip", "security-group", "subnet", "vpc"] :
    "${local.ec2_arn}:${kind}/*"
  ]

  environment_tags = {
    "aws:ResourceTag/Project"     = "PX-114"
    "aws:ResourceTag/Environment" = var.environment
  }

  infrastructure_read = [
    {
      Sid    = "ReadRegionalInfrastructure"
      Effect = "Allow"
      Action = [
        "ec2:Describe*", "eks:Describe*", "eks:List*",
        "rds:Describe*", "rds:ListTagsForResource", "logs:DescribeLogGroups",
      ]
      Resource  = "*"
      Condition = { StringEquals = { "aws:RequestedRegion" = local.region } }
    },
    {
      Sid      = "ReadLabRoles"
      Effect   = "Allow"
      Action   = ["iam:GetRole", "iam:ListAttachedRolePolicies", "iam:ListRolePolicies", "iam:ListRoleTags"]
      Resource = local.eks_service_roles
    },
    {
      Sid      = "ReadEksAmiMetadata"
      Effect   = "Allow"
      Action   = ["ssm:GetParameter", "ssm:GetParameters"]
      Resource = "arn:aws:ssm:${local.region}::parameter/aws/service/eks/*"
    },
  ]

  infrastructure_write = [
    {
      Sid      = "CreateTaggedNetworkResources"
      Effect   = "Allow"
      Action   = local.network_create_actions
      Resource = local.network_resource_arns
      Condition = { StringEquals = {
        "aws:RequestTag/Project"     = "PX-114"
        "aws:RequestTag/Environment" = var.environment
      } }
    },
    {
      Sid       = "UseTaggedParentsForNetworkCreation"
      Effect    = "Allow"
      Action    = ["ec2:CreateNatGateway", "ec2:CreateRouteTable", "ec2:CreateSecurityGroup", "ec2:CreateSubnet"]
      Resource  = local.network_parent_arns
      Condition = { StringEquals = local.environment_tags }
    },
    {
      Sid      = "CreateTaggedSecurityGroupRules"
      Effect   = "Allow"
      Action   = ["ec2:AuthorizeSecurityGroupIngress", "ec2:AuthorizeSecurityGroupEgress"]
      Resource = "${local.ec2_arn}:security-group-rule/*"
      Condition = { StringEquals = {
        "aws:RequestTag/Project"     = "PX-114"
        "aws:RequestTag/Environment" = var.environment
      } }
    },
    {
      Sid      = "TagNetworkResourcesAtCreation"
      Effect   = "Allow"
      Action   = "ec2:CreateTags"
      Resource = local.network_resource_arns
      Condition = { StringEquals = {
        "ec2:CreateAction" = [
          for action in concat(local.network_create_actions, ["ec2:AuthorizeSecurityGroupIngress", "ec2:AuthorizeSecurityGroupEgress"]) :
          trimprefix(action, "ec2:")
        ]
      } }
    },
    {
      Sid    = "ManageTaggedNetworkResources"
      Effect = "Allow"
      Action = [
        "ec2:AssociateRouteTable", "ec2:ReplaceRouteTableAssociation", "ec2:DisassociateRouteTable",
        "ec2:AttachInternetGateway", "ec2:DetachInternetGateway",
        "ec2:CreateRoute", "ec2:ReplaceRoute", "ec2:DeleteRoute",
        "ec2:AuthorizeSecurityGroupIngress", "ec2:AuthorizeSecurityGroupEgress",
        "ec2:RevokeSecurityGroupIngress", "ec2:RevokeSecurityGroupEgress",
        "ec2:ModifySubnetAttribute", "ec2:ModifyVpcAttribute",
        "ec2:DeleteInternetGateway", "ec2:DeleteNatGateway", "ec2:DeleteRouteTable",
        "ec2:DeleteSecurityGroup", "ec2:DeleteSubnet", "ec2:DeleteVpc", "ec2:ReleaseAddress",
        "ec2:CreateTags", "ec2:DeleteTags",
      ]
      Resource  = local.network_resource_arns
      Condition = { StringEquals = local.environment_tags }
    },
    {
      Sid    = "ManageLabEks"
      Effect = "Allow"
      Action = "eks:*"
      Resource = [
        "${local.eks_arn}:cluster/${local.infra_name}",
        "${local.eks_arn}:nodegroup/${local.infra_name}/*/*",
        "${local.eks_arn}:addon/${local.infra_name}/*/*",
        "${local.eks_arn}:access-entry/${local.infra_name}/*",
      ]
    },
    {
      Sid      = "ManageLabLogs"
      Effect   = "Allow"
      Action   = ["logs:CreateLogGroup", "logs:DeleteLogGroup", "logs:PutRetentionPolicy", "logs:TagResource", "logs:UntagResource", "logs:ListTagsForResource", "logs:TagLogGroup", "logs:ListTagsLogGroup"]
      Resource = ["${local.logs_arn}:log-group:/aws/eks/${local.infra_name}/cluster", "${local.logs_arn}:log-group:/aws/eks/${local.infra_name}/cluster:*"]
    },
    {
      Sid      = "ManageLabDatabase"
      Effect   = "Allow"
      Action   = ["rds:CreateDBInstance", "rds:ModifyDBInstance", "rds:DeleteDBInstance", "rds:CreateDBSubnetGroup", "rds:ModifyDBSubnetGroup", "rds:DeleteDBSubnetGroup", "rds:AddTagsToResource", "rds:RemoveTagsFromResource"]
      Resource = ["${local.rds_arn}:db:${local.infra_name}-postgres", "${local.rds_arn}:subgrp:${local.infra_name}"]
    },
    {
      Sid      = "DescribeRegionalKmsKeysForDatabase"
      Effect   = "Allow"
      Action   = "kms:DescribeKey"
      Resource = "arn:aws:kms:${local.region}:${local.account_id}:key/*"
    },
    {
      Sid      = "AllowRdsManagedPasswordCreation"
      Effect   = "Allow"
      Action   = ["secretsmanager:CreateSecret", "secretsmanager:TagResource"]
      Resource = "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:rds!db-*"
    },
    {
      Sid      = "ManageEksServiceRoles"
      Effect   = "Allow"
      Action   = ["iam:CreateRole", "iam:UpdateAssumeRolePolicy", "iam:DeleteRole", "iam:TagRole", "iam:UntagRole"]
      Resource = local.eks_service_roles
    },
    {
      Sid       = "AttachEksManagedPolicies"
      Effect    = "Allow"
      Action    = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
      Resource  = local.eks_service_roles
      Condition = { ArnEquals = { "iam:PolicyARN" = local.eks_managed_policies } }
    },
    {
      Sid       = "PassOnlyLabEksRoles"
      Effect    = "Allow"
      Action    = "iam:PassRole"
      Resource  = local.eks_service_roles
      Condition = { StringEquals = { "iam:PassedToService" = ["eks.amazonaws.com", "ec2.amazonaws.com", "eks-nodegroup.amazonaws.com"] } }
    },
    {
      Sid      = "ReadEksNodegroupServiceLinkedRole"
      Effect   = "Allow"
      Action   = "iam:GetRole"
      Resource = "arn:aws:iam::${local.account_id}:role/aws-service-role/eks-nodegroup.amazonaws.com/AWSServiceRoleForAmazonEKSNodegroup"
    },
    {
      Sid      = "CreateRequiredServiceLinkedRoles"
      Effect   = "Allow"
      Action   = "iam:CreateServiceLinkedRole"
      Resource = "arn:aws:iam::${local.account_id}:role/aws-service-role/*"
      Condition = { StringEquals = { "iam:AWSServiceName" = [
        "eks.amazonaws.com", "eks-nodegroup.amazonaws.com",
        "autoscaling.amazonaws.com", "rds.amazonaws.com",
      ] } }
    },
  ]
}

resource "aws_iam_role_policy" "github_infra" {
  for_each = local.github_environments
  name     = "px114-terraform-infra"
  role     = aws_iam_role.github[each.key].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      local.infrastructure_read,
      [{
        Sid      = "ReadOwnRunnerRole"
        Effect   = "Allow"
        Action   = "iam:GetRole"
        Resource = aws_iam_role.github[each.key].arn
      }],
      [for statement in local.infrastructure_write : statement if each.key != "production-plan"],
    )
  })
}
