variable "eks_operator_principal_arn" {
  description = "Optional IAM principal for initial EKS setup and release verification."
  type        = string
  default     = null
}

resource "aws_eks_access_entry" "operator" {
  count = var.eks_operator_principal_arn == null ? 0 : 1

  cluster_name  = module.eks.cluster_name
  principal_arn = var.eks_operator_principal_arn
  type          = "STANDARD"

  lifecycle {
    precondition {
      condition     = can(regex("^arn:aws:iam::${local.target.account_id}:(role|user)/.+$", var.eks_operator_principal_arn))
      error_message = "The EKS operator must be an IAM user or role in the target account."
    }
  }
}

resource "aws_eks_access_policy_association" "operator" {
  count = var.eks_operator_principal_arn == null ? 0 : 1

  cluster_name  = aws_eks_access_entry.operator[0].cluster_name
  principal_arn = aws_eks_access_entry.operator[0].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}
