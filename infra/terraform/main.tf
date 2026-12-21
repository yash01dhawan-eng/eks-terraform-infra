locals {
  # Two AZs are enough for practice and match the earlier eksctl attempt.
  azs = ["us-east-1c", "us-east-1d"]

  tags = {
    Project     = "eks-practice"
    Environment = "practice"
    ManagedBy   = "terraform"
  }

  # Fargate profiles are namespace-bound: a pod only schedules on Fargate
  # when its namespace matches a profile selector. One profile per
  # namespace that runs pods. A profile itself is free; pods bill per use.
  fargate_namespaces = {
    kube_system = "kube-system" # CoreDNS and system add-ons
    argocd      = "argocd"      # Argo CD control plane
    dev         = "dev"
    test        = "test"
    prod        = "prod"
  }

  # Optional cluster-admin access entry for the admin EC2 role, so kubectl
  # works from there. Empty variable means no extra access entry.
  access_entries = var.admin_role_arn == "" ? {} : {
    admin = {
      principal_arn = var.admin_role_arn
      policy_associations = {
        cluster_admin = {
          policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = {
            type = "cluster"
          }
        }
      }
    }
  }
}

################################################################################
# VPC
#
# Public subnets host the NAT gateway and (later) the ALB. Private subnets
# host the Fargate pods. Subnet tags are how the AWS Load Balancer
# Controller discovers where it may place load balancers.
################################################################################

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = var.cluster_name
  cidr = "10.0.0.0/16"

  azs             = local.azs
  private_subnets = ["10.0.1.0/24", "10.0.2.0/24"]
  public_subnets  = ["10.0.101.0/24", "10.0.102.0/24"]

  # Single NAT gateway keeps practice cost down. Production runs one NAT
  # gateway per AZ so an AZ failure does not cut egress for the others.
  enable_nat_gateway = true
  single_nat_gateway = true

  public_subnet_tags = {
    "kubernetes.io/role/elb"                    = 1
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb"           = 1
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }

  tags = local.tags
}

################################################################################
# EKS cluster (Fargate only, no managed node groups)
#
# Input names follow the module v21 line: name, kubernetes_version,
# endpoint_public_access, addons. Older v20 examples use cluster_name,
# cluster_version, cluster_endpoint_public_access and cluster_addons.
################################################################################

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  # Public endpoint for practice so kubectl works from the admin EC2.
  # Production uses a private endpoint behind VPN or a bastion host.
  endpoint_public_access = true

  # The identity running Terraform (the pipeline OIDC role) becomes cluster
  # admin through an access entry.
  enable_cluster_creator_admin_permissions = true
  access_entries                           = local.access_entries

  # EKS Auto Mode stays off: compute is Fargate profiles, declared below.
  compute_config = {
    enabled = false
  }

  # IRSA: creates the cluster OIDC provider so a Kubernetes ServiceAccount
  # can assume an IAM role with short-lived credentials.
  enable_irsa = true

  addons = {
    coredns = {}
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
    }
  }

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  fargate_profiles = {
    for key, namespace in local.fargate_namespaces : key => {
      name = "fp-${namespace}"
      selectors = [
        { namespace = namespace }
      ]
    }
  }

  tags = local.tags
}
