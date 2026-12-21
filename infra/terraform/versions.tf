terraform {
  required_version = ">= 1.5.7"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # The EKS module v21 line requires AWS provider >= 6.59.
      version = "~> 6.0"
    }
  }

  # Remote state in S3 with native lockfile locking. The key is separate
  # from the ECS practice stack so the two states never collide.
  backend "s3" {
    bucket       = "yash-terraform-state-394281571893-us-east-1"
    key          = "eks-practice/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "eks-practice"
      Environment = "practice"
      ManagedBy   = "terraform"
      Repository  = "eks-terraform-infra"
    }
  }
}
