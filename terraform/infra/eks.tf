module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name                    = local.name
  kubernetes_version      = "1.35"
  endpoint_private_access = true
  endpoint_public_access  = false
  authentication_mode     = "API"

  iam_role_name            = "${local.name}-eks-cluster"
  iam_role_use_name_prefix = false

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  enable_irsa                            = false
  create_kms_key                         = false
  encryption_config                      = null
  cloudwatch_log_group_retention_in_days = 7

  addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni    = { before_compute = true }
  }

  eks_managed_node_groups = {
    system = {
      name                       = "${local.name}-system"
      iam_role_name              = "${local.name}-eks-node"
      iam_role_use_name_prefix   = false
      iam_role_attach_cni_policy = true
      create_launch_template     = false
      use_custom_launch_template = false
      ami_type                   = "AL2023_x86_64_STANDARD"
      instance_types             = ["t3.medium"]
      min_size                   = 1
      max_size                   = 2
      desired_size               = 1
    }
  }
}

output "eks_cluster_name" {
  value = module.eks.cluster_name
}
