variable "namespace" {
  description = "Kubernetes namespace for the monitoring stack"
  type        = string
  default     = "monitoring"
}

variable "prometheus_chart_version" {
  description = "Version of the prometheus-community/prometheus Helm chart"
  type        = string
  default     = "31.3.1"
}

variable "grafana_chart_version" {
  description = "Version of the grafana/grafana Helm chart"
  type        = string
  default     = "10.5.15"
}
