# One shared namespace for both releases (instead of create_namespace on each).
resource "kubernetes_namespace" "monitoring" {
  metadata {
    name = var.namespace
  }
}

# Release name "prometheus" → service "prometheus-server" (the name used in port-forward).
resource "helm_release" "prometheus" {
  name       = "prometheus"
  namespace  = var.namespace
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "prometheus"
  version    = var.prometheus_chart_version
  timeout    = 600

  values = [file("${path.module}/prometheus-values.yaml")]

  depends_on = [kubernetes_namespace.monitoring]
}

# Grafana (grafana/grafana). Release name "grafana" yields the "grafana" service
# the port-forward expects. The Prometheus data source and the dashboards are
# pre-configured in grafana-values.yaml (no manual UI steps).
resource "helm_release" "grafana" {
  name       = "grafana"
  namespace  = var.namespace
  repository = "https://grafana.github.io/helm-charts"
  chart      = "grafana"
  version    = var.grafana_chart_version
  timeout    = 600

  values = [file("${path.module}/grafana-values.yaml")]

  # Grafana's data source targets the Prometheus service, so Prometheus goes first.
  depends_on = [
    kubernetes_namespace.monitoring,
    helm_release.prometheus,
  ]
}
