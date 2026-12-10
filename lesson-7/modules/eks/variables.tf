variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
  default     = "devops-lab-eks"
}

variable "cluster_version" {
  description = "Kubernetes version for the EKS cluster"
  type        = string
  default     = "1.30"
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

# Prefix and boundary are required by the corporate account for IAM roles.
variable "role_prefix" {
  description = "Required prefix for IAM role names"
  type        = string
  default     = "focc-"
}

variable "permissions_boundary" {
  description = "Name of the policy used as permissions boundary for IAM roles"
  type        = string
  default     = "Foundations-of-Cloud-Computing-lab-scope"
}
