variable "cluster_name" {
  description = "Name of the Kubernetes cluster"
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the EKS OIDC provider for IRSA"
  type        = string
}

variable "oidc_provider_url" {
  description = "URL of the EKS OIDC provider for IRSA"
  type        = string
}
