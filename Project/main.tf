terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

data "aws_eks_cluster" "eks" {
  name = module.eks.cluster_name
}

# Authenticate via `aws eks get-token` (exec) instead of a static token data source.
# A static data.aws_eks_cluster_auth token expires after ~15 min and breaks long-running
# helm operations (e.g. Jenkins first boot); exec fetches a fresh token on every API call.
provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.eks.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.eks.certificate_authority[0].data)
    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name, "--region", "us-east-1"]
    }
  }
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.eks.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.eks.certificate_authority[0].data)
  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name, "--region", "us-east-1"]
  }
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

module "jenkins" {
  source       = "./modules/jenkins"
  cluster_name = module.eks.cluster_name
  providers = {
    helm       = helm
    kubernetes = kubernetes
  }
}

module "argo_cd" {
  source        = "./modules/argo_cd"
  namespace     = "argocd"
  chart_version = "7.7.0"
  providers = {
    helm = helm
  }
}

module "monitoring" {
  source    = "./modules/monitoring"
  namespace = "monitoring"
  providers = {
    helm       = helm
    kubernetes = kubernetes
  }
}

module "rds" {
  source = "./modules/rds"

  name                  = "django-db"
  use_aurora            = var.use_aurora
  aurora_instance_count = 2

  # --- Aurora-only (applied when use_aurora = true) ---
  engine_cluster                = "aurora-postgresql"
  engine_version_cluster        = "17.12"
  parameter_group_family_aurora = "aurora-postgresql17"

  # --- RDS-only (applied when use_aurora = false) ---
  engine                     = "postgres"
  engine_version             = "17.12"
  parameter_group_family_rds = "postgres17"

  # Common
  instance_class          = "db.t3.medium"
  allocated_storage       = 20
  db_name                 = "django_db"
  username                = "django"
  password                = var.db_password
  subnet_private_ids      = module.vpc.private_subnet_ids
  subnet_public_ids       = module.vpc.public_subnet_ids
  publicly_accessible     = false
  vpc_id                  = module.vpc.vpc_id
  allowed_cidr_blocks     = ["10.0.0.0/16"] # VPC CIDR — DB reachable only from inside the VPC
  multi_az                = true            # standard RDS only — Aurora is multi-AZ by design and ignores this
  backup_retention_period = 7
  parameters = {
    max_connections = "200"
    log_statement   = "all"
  }
  instance_parameters = {
    work_mem = "4096"
  }

  tags = {
    Environment = "dev"
    Project     = "django-app"
  }
}

