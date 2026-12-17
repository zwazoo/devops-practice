data "aws_iam_role" "jenkins_kaniko" {
  name = "focc-${var.cluster_name}-jenkins-kaniko"
}

resource "aws_eks_pod_identity_association" "jenkins" {
  cluster_name    = var.cluster_name
  namespace       = "jenkins"
  service_account = "jenkins-sa"
  role_arn        = data.aws_iam_role.jenkins_kaniko.arn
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
  depends_on = [helm_release.jenkins]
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

  # StorageClass must exist first, otherwise the Jenkins PVC stays Pending
  depends_on = [kubernetes_storage_class_v1.ebs_sc]
}
