# Django on AWS EKS

Infrastructure and deployment of a Django application on Kubernetes (Amazon EKS). Terraform provisions the network, container registry, and EKS cluster. Helm deploys the application with a LoadBalancer Service, ConfigMap, and horizontal pod autoscaling.

## Structure

```
.
├── main.tf          # AWS provider and module definitions
├── backend.tf       # S3 backend + DynamoDB for state storage
├── outputs.tf       # Aggregated outputs from all modules
├── modules/
│   ├── s3-backend/  # S3 bucket + DynamoDB for state locking
│   ├── vpc/         # VPC, subnets, IGW, NAT Gateway, Route Tables
│   ├── ecr/         # Elastic Container Registry
│   └── eks/         # EKS cluster, IAM roles, node group
└── charts/
    └── django-app/  # Helm chart (Deployment, Service, ConfigMap, HPA)
```

## Terraform Modules

| Module       | Description                                                         |
| ------------ | ------------------------------------------------------------------- |
| `s3-backend` | S3 bucket for state files + DynamoDB for state locking              |
| `vpc`        | VPC `10.0.0.0/16`, public/private subnets, IGW, NAT Gateway, routes |
| `ecr`        | Container registry with image scanning on push                      |
| `eks`        | Kubernetes cluster, IAM roles, managed node group                   |

### `eks`

| Resource                 | Description                                              |
| ------------------------ | -------------------------------------------------------- |
| `aws_iam_role` (cluster) | Control plane role with `AmazonEKSClusterPolicy`         |
| `aws_iam_role` (node)    | Node role: Worker + CNI + ECR read-only                  |
| `aws_eks_cluster`        | Cluster spanning public and private subnets              |
| `aws_eks_node_group`     | Managed node group in private subnets                    |
| `aws_ec2_tag`            | Subnet tags required for automatic LoadBalancer creation |

IAM roles are created with the `focc-` prefix and a permissions boundary — required by the corporate account policy (otherwise `AccessDenied`). Configurable via `role_prefix` and `permissions_boundary` variables.

## Helm Chart `charts/django-app`

| Template          | Description                                                     |
| ----------------- | --------------------------------------------------------------- |
| `deployment.yaml` | Pod with the Django image from ECR, env injected via ConfigMap  |
| `service.yaml`    | **LoadBalancer** Service for external access                    |
| `configmap.yaml`  | Application environment variables from `values.yaml` → `config` |
| `hpa.yaml`        | HorizontalPodAutoscaler: **2–6 pods at CPU > 70%**              |

Key `values.yaml` settings:

```yaml
image:
  repository: <ECR_URL>/django-app
  tag: latest
service:
  type: LoadBalancer
  port: 8000
autoscaling:
  enabled: true
  minReplicas: 2
  maxReplicas: 6
  targetCPUUtilizationPercentage: 70
```

## Prerequisites

- Terraform >= 1.0, `kubectl`, `helm`, Docker, AWS CLI
- Region: **us-east-1**

## First Run

The S3 bucket and DynamoDB table do not exist yet, so the backend is initialized locally first.

1. Comment out the contents of `backend.tf`
2. Create the backend resources:
   ```bash
   terraform init
   terraform apply -target=module.s3_backend
   ```
3. Uncomment `backend.tf` and migrate state to S3:
   ```bash
   terraform init -migrate-state
   ```

## Deployment

### 1. Infrastructure

```bash
terraform apply
```

This creates the VPC, ECR, and EKS cluster with a node group. EKS takes ~15 minutes to provision. Useful outputs:

```bash
terraform output ecr_repository_url     # URL for docker push
terraform output eks_cluster_name       # cluster name
terraform output kubeconfig_command     # ready-to-run kubectl command
```

### 2. Cluster access

```bash
aws eks update-kubeconfig --region us-east-1 --name devops-lab-eks
kubectl get nodes
```

### 3. Push Django image to ECR

```bash
ECR_URL=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password --region us-east-1 \
  | docker login --username AWS --password-stdin "${ECR_URL%/*}"

docker build -t django-app ./django
docker tag django-app:latest "$ECR_URL:latest"
docker push "$ECR_URL:latest"
```

Update `charts/django-app/values.yaml` → `image.repository` with `$ECR_URL`.

### 4. Deploy

```bash
helm upgrade --install my-django ./charts/django-app

kubectl get deployment,svc,configmap,hpa
kubectl get svc my-django-django -o wide   # EXTERNAL-IP is the LoadBalancer address
```

The application is reachable at the `EXTERNAL-IP` on port 80.

## Teardown

The cluster, nodes, NAT Gateway, and LoadBalancer are billed hourly — remove them right after verification.

1. Remove the application (deletes the LoadBalancer):
   ```bash
   helm uninstall my-django
   ```
2. Destroy EKS first, then VPC and ECR:
   ```bash
   terraform destroy -target=module.eks
   terraform destroy -target=module.vpc -target=module.ecr
   ```
3. Migrate state back to a local file (comment out `backend.tf` → `terraform init -migrate-state`).
4. Clear all object versions from the S3 bucket, then:
   ```bash
   terraform destroy
   ```
