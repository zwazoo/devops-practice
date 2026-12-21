# S3 Backend

output "s3_bucket_url" {
  description = "URL of the S3 bucket for Terraform state"
  value       = module.s3_backend.s3_bucket_url
}

output "dynamodb_table_name" {
  description = "Name of the DynamoDB table for state locking"
  value       = module.s3_backend.dynamodb_table_name
}

# VPC

output "vpc_id" {
  description = "ID of the created VPC"
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "List of public subnet IDs"
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "List of private subnet IDs"
  value       = module.vpc.private_subnet_ids
}

# ECR

output "ecr_repository_url" {
  description = "ECR repository URL for docker push/pull"
  value       = module.ecr.repository_url
}

# EKS

output "eks_cluster_name" {
  description = "Name of the EKS cluster"
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "API endpoint of the EKS cluster"
  value       = module.eks.cluster_endpoint
}

output "eks_node_role_arn" {
  description = "IAM role ARN for EKS Worker Nodes"
  value       = module.eks.node_role_arn
}

output "kubeconfig_command" {
  description = "Command to configure kubectl"
  value       = "aws eks update-kubeconfig --region us-east-1 --name ${module.eks.cluster_name}"
}

# Jenkins

output "jenkins_release" {
  value = module.jenkins.jenkins_release_name
}

output "jenkins_namespace" {
  value = module.jenkins.jenkins_namespace
}

# Argo CD

output "argocd_admin_password_cmd" {
  description = "Command to retrieve Argo CD initial admin password"
  value       = module.argo_cd.admin_password
}

# Monitoring (Prometheus + Grafana)

output "monitoring_namespace" {
  description = "Namespace the monitoring stack runs in"
  value       = module.monitoring.namespace
}

output "grafana_admin_password_cmd" {
  description = "Command to retrieve the Grafana admin password"
  value       = module.monitoring.grafana_admin_password_cmd
}

output "grafana_port_forward_cmd" {
  description = "Port-forward command to open Grafana"
  value       = module.monitoring.grafana_port_forward_cmd
}

output "prometheus_port_forward_cmd" {
  description = "Port-forward command to open Prometheus"
  value       = module.monitoring.prometheus_port_forward_cmd
}

# RDS / Aurora

output "db_endpoint" {
  description = "Database connection endpoint (RDS instance or Aurora writer)"
  value       = module.rds.endpoint
}

output "db_reader_endpoint" {
  description = "Aurora cluster reader endpoint (null for standard RDS)"
  value       = module.rds.reader_endpoint
}

output "db_port" {
  description = "Database connection port"
  value       = module.rds.port
}
