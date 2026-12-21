variable "aws_region" {
  description = "AWS region for the EKS practice cluster"
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
  default     = "eks-practice"
}

variable "kubernetes_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.37"
}

variable "admin_role_arn" {
  description = <<-EOT
    Optional IAM role ARN that receives a cluster-admin EKS access entry,
    for example the admin EC2 instance role used for kubectl. Leave empty
    to skip the access entry; the pipeline identity that creates the
    cluster is granted admin through enable_cluster_creator_admin_permissions.
  EOT
  type        = string
  default     = ""
}
