data "aws_iam_role" "ebs_csi_role" {
  name = "focc-${var.cluster_name}-ebs-csi"
}

resource "aws_eks_addon" "pod_identity_agent" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "eks-pod-identity-agent"
}

resource "aws_eks_pod_identity_association" "ebs_csi" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = "kube-system"
  service_account = "ebs-csi-controller-sa"
  role_arn        = data.aws_iam_role.ebs_csi_role.arn
  depends_on      = [aws_eks_addon.pod_identity_agent]
}

resource "aws_eks_addon" "ebs_csi_driver" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "aws-ebs-csi-driver"
  addon_version               = "v1.69.0-eksbuild.1"
  resolve_conflicts_on_update = "PRESERVE"
  depends_on                  = [aws_eks_pod_identity_association.ebs_csi]
}

# metrics-server — supplies the pod/node CPU & memory metrics the HPA needs to scale
resource "aws_eks_addon" "metrics_server" {
  cluster_name = aws_eks_cluster.this.name
  addon_name   = "metrics-server"
}
