data "aws_iam_role" "jenkins_kaniko" {
  name = "focc-${var.cluster_name}-jenkins-kaniko"
}

resource "aws_eks_pod_identity_association" "jenkins" {
  cluster_name    = var.cluster_name
  namespace       = "jenkins"
  service_account = "jenkins-sa"
  role_arn        = data.aws_iam_role.jenkins_kaniko.arn

  depends_on = [kubernetes_service_account.jenkins_sa]
}

resource "kubernetes_storage_class_v1" "ebs_sc" {
  metadata {
    name = "ebs-sc"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = "true"
    }
  }

  storage_provisioner = "ebs.csi.aws.com"
  reclaim_policy      = "Delete"
  volume_binding_mode = "WaitForFirstConsumer"

  parameters = {
    type = "gp3"
  }
}

resource "kubernetes_service_account" "jenkins_sa" {
  metadata {
    name      = "jenkins-sa"
    namespace = "jenkins"
  }
}

resource "helm_release" "jenkins" {
  name             = "jenkins"
  namespace        = "jenkins"
  repository       = "https://charts.jenkins.io"
  chart            = "jenkins"
  version          = "5.15.12"
  create_namespace = true
  timeout          = 900 # Jenkins first boot (PVC provisioning + plugin install) often exceeds the 300s default

  values = [
    file("${path.module}/values.yaml")
  ]

  # The ServiceAccount (values.yaml has create: false), its Pod Identity association, and the
  # StorageClass must all exist BEFORE the chart — otherwise the controller pod can't start
  # (missing jenkins-sa) and the PVC stays Pending.
  depends_on = [
    kubernetes_storage_class_v1.ebs_sc,
    kubernetes_service_account.jenkins_sa,
    aws_eks_pod_identity_association.jenkins,
  ]
}
