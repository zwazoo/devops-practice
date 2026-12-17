# CI/CD Pipeline: Jenkins + Argo CD on AWS EKS

Full CI/CD pipeline for a Django application on Kubernetes. Terraform provisions the infrastructure (EKS, ECR, VPC). Jenkins builds and pushes Docker images to ECR and updates the Helm chart tag in Git. Argo CD watches the Git repository and automatically syncs the cluster state.

> **Note — single-repo branch strategy:** This project uses two branches of the same repository to simulate a two-repo GitOps setup: `lesson-4` acts as the application repository (Dockerfile, app code, Jenkinsfile) and `lesson-8-9` acts as the infrastructure repository (Terraform, Helm chart). In production, these would be separate repositories with separate access controls, credentials, and webhooks per team.

## CI/CD Flow

```
Developer push
      │
      ▼
  Jenkins (EKS pod)
  ├── Kaniko: docker build → ECR push
  └── Git container: update values.yaml tag → push to lesson-8-9
      │
      ▼
  Argo CD (watches Git)
  └── Helm sync → Kubernetes Deployment updated
```

## Project Structure

```
.
├── Jenkinsfile        # CI pipeline definition (reference copy — operational version lives in the app repo, lesson-4 branch)
├── README.md
└── Progect/
    ├── main.tf        # AWS + Helm providers, all module connections
    ├── backend.tf     # S3 backend + DynamoDB state locking
    ├── outputs.tf     # Aggregated outputs
    ├── modules/
    │   ├── s3-backend/    # S3 bucket + DynamoDB for Terraform state
    │   ├── vpc/           # VPC, subnets, IGW, NAT Gateway, route tables
    │   ├── ecr/           # Elastic Container Registry
    │   ├── eks/           # EKS cluster, node group, EBS CSI driver, Pod Identity
    │   ├── jenkins/       # Jenkins via Helm: StorageClass, ServiceAccount, Pod Identity, JCasC
    │   └── argo_cd/       # Argo CD via Helm + Application + Repository secrets
    │       └── charts/    # Helm chart that creates Argo CD Application CRDs
    └── charts/
        └── django-app/    # Django Helm chart (Deployment, Service, ConfigMap, HPA)
```

## Prerequisites

- Terraform >= 1.0, `kubectl`, `helm`, AWS CLI
- Region: **us-east-1**
- IAM roles created manually (corporate account restriction — see below)

## Step 1 — Bootstrap Terraform State

The S3 bucket does not exist yet on the first run.

```bash
cd Progect

# Comment out backend.tf contents, then:
terraform init
terraform apply -target=module.s3_backend

# Uncomment backend.tf, then migrate state:
terraform init -migrate-state
```

## Step 2 — Create IAM Roles (manual, corporate account)

Terraform cannot create IAM roles in this account. Create them in the AWS Console before `terraform apply`:

| Role                                 | Trust / Use case         | Required Policies                                                                         |
| ------------------------------------ | ------------------------ | ----------------------------------------------------------------------------------------- |
| `focc-eks-cluster-role-devops-lab`   | EKS → EKS                | `AmazonEKSClusterPolicy`                                                                  |
| `focc-eks-node-role-devops-lab`      | EC2                      | `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, `AmazonEC2ContainerRegistryReadOnly` |
| `focc-devops-lab-eks-ebs-csi`        | EKS → EKS - Pod Identity | `AmazonEBSCSIDriverPolicy`                                                                |
| `focc-devops-lab-eks-jenkins-kaniko` | EKS → EKS - Pod Identity | `AmazonEC2ContainerRegistryPowerUser`                                                     |

All roles require the `Foundations-of-Cloud-Computing-lab-scope` permissions boundary.

> **Note:** `iam:CreateOpenIDConnectProvider` is blocked in this account. IRSA is replaced by **EKS Pod Identity** — no OIDC provider needed. Terraform creates Pod Identity associations automatically; IAM roles are created manually.

## Step 3 — Apply Core Infrastructure

Apply VPC, ECR, and EKS first. Jenkins and Argo CD come after Step 5.

```bash
cd Progect
terraform apply -target=module.vpc -target=module.ecr -target=module.eks
```

EKS takes ~15 minutes.

## Step 4 — Configure kubectl

```bash
aws eks update-kubeconfig --region us-east-1 --name devops-lab-eks
kubectl get nodes
```

## Step 5 — Create Credentials Secrets and Update Repo URLs

Credentials are never stored in Git. Instead, they go into Kubernetes Secrets that are created before the Helm releases run. Terraform's `create_namespace = true` is a no-op when a namespace already exists.

### Jenkins

Jenkins uses JCasC environment variable substitution (`${GITHUB_USERNAME}`, `${GITHUB_PAT}`, `${GITHUB_REPO}`) — values are injected from a Kubernetes Secret at pod startup.

```bash
kubectl create namespace jenkins

kubectl create secret generic jenkins-github-creds \
  --from-literal=username=YOUR_GITHUB_USERNAME \
  --from-literal=pat=YOUR_GITHUB_PAT \
  --from-literal=repo=YOUR_REPO_NAME \
  -n jenkins
```

### Argo CD

Argo CD picks up any Kubernetes Secret labeled `argocd.argoproj.io/secret-type: repository` automatically.

```bash
kubectl create namespace argocd

kubectl create secret generic argocd-github-repo \
  --from-literal=type=git \
  --from-literal=url=https://github.com/zwazoo/devops-practice.git \
  --from-literal=username=YOUR_GITHUB_USERNAME \
  --from-literal=password=YOUR_GITHUB_PAT \
  -n argocd

kubectl label secret argocd-github-repo \
  argocd.argoproj.io/secret-type=repository \
  -n argocd
```

### Django application

The Helm chart deploys Postgres alongside Django (same namespace). Both need credentials from a Kubernetes Secret that must exist before Argo CD syncs for the first time:

```bash
kubectl create secret generic django-secret \
  --from-literal=POSTGRES_USER=django \
  --from-literal=POSTGRES_PASSWORD=YOUR_DB_PASSWORD \
  -n default
```

## Step 6 — Apply Jenkins and Argo CD

```bash
cd Progect
terraform apply
```

This deploys Jenkins (which reads the secret from Step 5) and Argo CD.

```bash
terraform output ecr_repository_url   # ECR URL for image push
terraform output eks_cluster_name     # cluster name
```

## Step 7 — Verify Jenkins

```bash
# Get Jenkins LoadBalancer URL
kubectl get svc -n jenkins jenkins

# Get admin password
kubectl get secret jenkins -n jenkins \
  -o jsonpath='{.data.jenkins-admin-password}' | base64 -d && echo

# Open in browser: http://<EXTERNAL-IP>
# Login: admin / <password from above>
```

Trigger the `seed-job` manually on first run — it creates the `django-docker` pipeline:

1. Open Jenkins UI → `seed-job` → **Build Now**
2. If the build fails with *"script not yet approved"*, go to **Manage Jenkins → In-process Script Approval** and approve the pending script, then re-run
3. After `seed-job` succeeds, the `django-docker` pipeline appears — run it via **Build Now**

After that, every push to `lesson-4` triggers it automatically.

The pipeline does:

1. `Kaniko` builds the Docker image from `Dockerfile`
2. Pushes to ECR with tag `v1.0.<BUILD_NUMBER>`
3. `alpine/git` clones the infra repo (`lesson-8-9` branch), updates `Progect/charts/django-app/values.yaml` → `tag: v1.0.<BUILD_NUMBER>`, commits and pushes

## Step 8 — Verify Argo CD

```bash
# Get Argo CD LoadBalancer URL
kubectl get svc -n argocd argo-cd-argocd-server

# Get initial admin password
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
```

Open the UI: **https://\<EXTERNAL-IP\>** — login with `admin` and the password above.

The `django-app` Application should show **Synced / Healthy**. After Jenkins pushes a new tag, Argo CD detects the Git change and automatically rolls out the new image.

## Teardown

Resources billed hourly — destroy immediately after verification.

```bash
helm uninstall jenkins -n jenkins
helm uninstall argo-cd -n argocd

terraform destroy -target=module.eks
terraform destroy -target=module.vpc -target=module.ecr
# Migrate state back to local (comment out backend.tf → terraform init -migrate-state)
# Empty S3 bucket versions, then:
terraform destroy
```
