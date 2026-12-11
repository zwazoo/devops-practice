variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
  default     = "devops-lab-eks"
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.32"
}

variable "public_subnet_ids" {
  description = "Public subnet IDs (for LoadBalancer and control plane)"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Private subnet IDs (for worker nodes)"
  type        = list(string)
}

variable "instance_types" {
  description = "Instance types for worker nodes"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "desired_size" {
  description = "Desired number of worker nodes"
  type        = number
  default     = 2
}

variable "min_size" {
  description = "Minimum number of worker nodes"
  type        = number
  default     = 2
}

variable "max_size" {
  description = "Maximum number of worker nodes"
  type        = number
  default     = 3
}

# IAM roles must be created manually in the AWS Console with the focc- prefix
# and the required permissions boundary before running terraform apply.
variable "cluster_role_arn" {
  description = "ARN of the pre-created IAM role for the EKS control plane (focc-eks-cluster-role)"
  type        = string
}

variable "node_role_arn" {
  description = "ARN of the pre-created IAM role for worker nodes (focc-eks-node-role)"
  type        = string
}
