data "aws_caller_identity" "current" {}

resource "aws_ecr_repository" "this" {
  name                 = var.ecr_name
  image_tag_mutability = "MUTABLE"
  force_delete         = true # lab: allow `terraform destroy` to remove the repo even with images/cache

  image_scanning_configuration {
    scan_on_push = var.scan_on_push
  }

  tags = {
    Name        = var.ecr_name
    Environment = "devops-lab"
  }
}

resource "aws_ecr_repository" "cache" {
  name                 = "${var.ecr_name}/cache"
  image_tag_mutability = "MUTABLE"
  force_delete         = true # lab: allow `terraform destroy` to remove the repo even with images/cache

  image_scanning_configuration {
    scan_on_push = false
  }

  tags = {
    Name        = "${var.ecr_name}/cache"
    Environment = "devops-lab"
  }
}

locals {
  ecr_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCurrentAccount"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability",
          "ecr:PutImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:DescribeRepositories",
          "ecr:ListImages"
        ]
      }
    ]
  })
}

resource "aws_ecr_repository_policy" "cache" {
  repository = aws_ecr_repository.cache.name
  policy     = local.ecr_policy
}

resource "aws_ecr_repository_policy" "this" {
  repository = aws_ecr_repository.this.name
  policy     = local.ecr_policy
}
