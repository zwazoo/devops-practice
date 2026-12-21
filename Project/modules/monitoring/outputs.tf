output "namespace" {
  description = "Namespace the monitoring stack runs in"
  value       = kubernetes_namespace.monitoring.metadata[0].name
}

output "prometheus_release_name" {
  value = helm_release.prometheus.name
}

output "grafana_release_name" {
  value = helm_release.grafana.name
}

output "grafana_admin_password_cmd" {
  description = "Command to retrieve the auto-generated Grafana admin password"
  value       = "kubectl get secret -n ${var.namespace} grafana -o jsonpath=\"{.data.admin-password}\" | base64 --decode"
}

output "grafana_port_forward_cmd" {
  description = "Open Grafana locally at http://localhost:3000 (admin / password above)"
  value       = "kubectl port-forward svc/grafana 3000:80 -n ${var.namespace}"
}

output "prometheus_port_forward_cmd" {
  description = "Open Prometheus locally at http://localhost:9090"
  value       = "kubectl port-forward svc/prometheus-server 9090:80 -n ${var.namespace}"
}
