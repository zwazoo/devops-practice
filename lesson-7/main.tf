terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# S3 bucket and DynamoDB table for storing Terraform state
module "s3_backend" {
  source      = "./modules/s3-backend"
  bucket_name = "terraform-state-llytvynova"
  table_name  = "terraform-locks"
}

# VPC module
module "vpc" {
  source             = "./modules/vpc"
  vpc_cidr_block     = "10.0.0.0/16"
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets    = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]
  availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]
  vpc_name           = "devops-lab"
}

# ECR module
module "ecr" {
  source       = "./modules/ecr"
  ecr_name     = "django-app"
  scan_on_push = true
}

# IAM roles are created manually in the AWS Console — Terraform only reads their ARNs.
data "aws_iam_role" "eks_cluster" {
  name = "focc-eks-cluster-role-devops-lab"
}

data "aws_iam_role" "eks_node" {
  name = "focc-eks-node-role-devops-lab"
}

# EKS module — deployed into the existing VPC.
module "eks" {
  source             = "./modules/eks"
  cluster_name       = "devops-lab-eks"
  public_subnet_ids  = module.vpc.public_subnet_ids
  private_subnet_ids = module.vpc.private_subnet_ids
  cluster_role_arn   = data.aws_iam_role.eks_cluster.arn
  node_role_arn      = data.aws_iam_role.eks_node.arn
}
