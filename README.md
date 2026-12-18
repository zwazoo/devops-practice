# CI/CD Pipeline: Jenkins + Argo CD on AWS EKS

Full CI/CD pipeline for a Django application on Kubernetes. Terraform provisions the infrastructure (EKS, ECR, VPC). Jenkins builds and pushes Docker images to ECR and updates the Helm chart tag in Git. Argo CD watches the Git repository and automatically syncs the cluster state.

> **Two-repository GitOps setup:** Application code (Dockerfile, Jenkinsfile) lives in [django-app](https://github.com/zwazoo/django-app) (`main` branch). Infrastructure code (Terraform, Helm charts, Argo CD) lives in this repository (`lesson-db-module` branch).

## CI/CD Flow

```
Developer push
      │
      ▼
  Jenkins (EKS pod)
  ├── Kaniko: docker build → ECR push
  └── Git container: update values.yaml tag → push to lesson-db-module
      │
      ▼
  Argo CD (watches Git)
  └── Helm sync → Kubernetes Deployment updated
```

## Project Structure

```
.
├── Jenkinsfile        # CI pipeline definition (reference copy — operational version lives in github.com/zwazoo/django-app)
├── README.md
└── Project/
    ├── main.tf        # AWS + Helm providers, all module connections
    ├── backend.tf     # S3 backend + DynamoDB state locking
    ├── outputs.tf     # Aggregated outputs
    ├── modules/
    │   ├── s3-backend/    # S3 bucket + DynamoDB for Terraform state
    │   ├── vpc/           # VPC, subnets, IGW, NAT Gateway, route tables
    │   ├── ecr/           # Elastic Container Registry
    │   ├── eks/           # EKS cluster, node group, EBS CSI driver, metrics-server, Pod Identity
    │   ├── rds/           # Reusable RDS / Aurora module (subnet group, SG, parameter group)
    │   ├── jenkins/       # Jenkins via Helm: StorageClass, ServiceAccount, Pod Identity, JCasC
    │   └── argo_cd/       # Argo CD via Helm + Application + Repository secrets
    │       └── charts/    # Helm chart that creates Argo CD Application CRDs
    └── charts/
        └── django-app/    # Django Helm chart (Deployment, Service, ConfigMap, HPA)
```

## Database Module (RDS / Aurora)

A reusable module provisions **either** a standard Amazon RDS instance **or** an
Aurora cluster from the same code, switched by the `use_aurora` flag. It also
creates a DB subnet group, security group, and parameter group.

This managed database is the **Django application's database** — the in-cluster
Postgres from the previous lesson is disabled (`postgres.enabled: false`). Django
connects to it via the `POSTGRES_HOST` endpoint (wired in Step 6 below).

The master password is never committed — pass it as an environment variable in
CloudShell before applying (same pattern as the Kubernetes secrets above):

```bash
export TF_VAR_db_password='YOUR_DB_PASSWORD'

terraform apply                      # standard RDS (default)
terraform apply -var use_aurora=true # Aurora cluster
```

Database access is scoped to the VPC CIDR (`allowed_cidr_blocks`), not open to the internet.

Full usage, variables, and outputs: [`Project/modules/rds/README.md`](Project/modules/rds/README.md).

## Prerequisites

- Terraform >= 1.0, `kubectl`, `helm`, AWS CLI
- Region: **us-east-1**
- IAM roles created manually (corporate account restriction — see below)

## Step 1 — Bootstrap Terraform State

The S3 bucket does not exist yet on the first run.

```bash
cd Project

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
cd Project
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

Django connects to the managed **RDS / Aurora** database (the in-cluster Postgres is disabled). Create the credentials Secret before the first Argo CD sync — the values must match the RDS master user (`django`) and the same password you pass to Terraform via `TF_VAR_db_password`:

```bash
kubectl create secret generic django-secret \
  --from-literal=POSTGRES_USER=django \
  --from-literal=POSTGRES_PASSWORD=YOUR_DB_PASSWORD \
  -n default
```

## Step 6 — Apply Jenkins, Argo CD and the Database

```bash
cd Project
export TF_VAR_db_password='YOUR_DB_PASSWORD'   # same value as the django-secret
terraform apply                                # add -var use_aurora=true for Aurora
```

This deploys Jenkins (which reads the secret from Step 5), Argo CD, and the RDS / Aurora database.

```bash
terraform output ecr_repository_url   # ECR URL for image push
terraform output eks_cluster_name     # cluster name
terraform output db_endpoint          # database endpoint for Django
```

### Point Django at the database

The database endpoint is only known after `apply`, so wire it into the Helm
values that Argo CD reads (one-time manual step, like the secrets above):

```bash
# 1. Get the endpoint
terraform output -raw db_endpoint

# 2. Set it in Project/charts/django-app/values.yaml:
#      config.POSTGRES_HOST: <endpoint from above>
#
# 3. Commit and push — Argo CD syncs Django against the managed database.
```

**Why `POSTGRES_HOST` lives in Git.** The endpoint is a DNS name, **not a secret**:
the database sits in private subnets with a VPC-scoped security group, and access
still requires the credentials in `django-secret` (which are _not_ in Git). Argo CD
reads the chart from Git, so the host has to be committed for a pure-GitOps sync.

**Caveat — it is dynamic.** The endpoint changes on every RDS recreate
(`destroy` → `apply`), so the committed value goes stale and must be updated.

**Cleaner alternatives (future iteration, not required for this lab):**

- A **Route53 private CNAME** (e.g. `db.devops-lab.internal` → RDS endpoint): Git
  holds a stable name, Terraform updates the record. _(Route53 may be blocked in the
  corporate lab account — verify first.)_
- A **Terraform-managed `kubernetes_secret`** carrying host + port + db + user +
  password from `module.rds.endpoint` and `var.db_password`: removes the manual
  `kubectl` secret, the Git wiring, and any password-mismatch risk in one place
  (values land in encrypted Terraform state, still never in Git). Requires the chart
  to stop creating its own ConfigMap so Terraform and Argo CD don't fight over it.

### Database migrations

The app connects to RDS but does not migrate on its own, so after the first deploy
apply the schema manually:

```bash
kubectl exec deploy/django-app-django -n default -- python manage.py migrate
kubectl exec deploy/django-app-django -n default -- python manage.py showmigrations   # [X] = applied
```

**Better (future):** run migrations automatically on each deploy — an `initContainer`
in the Deployment (reuses the app image, simplest), or a one-off Kubernetes `Job`
(runs once — preferred with multiple replicas). Both live in the Helm chart.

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
2. If the build fails with _"script not yet approved"_, go to **Manage Jenkins → In-process Script Approval** and approve the pending script, then re-run
3. After `seed-job` succeeds, the `django-docker` pipeline appears — run it via **Build Now**

After that, every push to `main` in the app repository triggers it automatically (Jenkins polls every 5 minutes).

The pipeline does:

1. `Kaniko` builds the Docker image from `Dockerfile`
2. Pushes to ECR with tag `v1.0.<BUILD_NUMBER>`
3. `alpine/git` clones the infra repo (`lesson-db-module` branch), updates `Project/charts/django-app/values.yaml` → `tag: v1.0.<BUILD_NUMBER>`, commits and pushes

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

## Step 9 — Verify the Application

```bash
kubectl get pods -n default                    # django-app-django 1/1 Running, no "db" pod
kubectl get hpa -n default                     # cpu: X%/70% (not <unknown>)
kubectl get svc -n default django-app-django   # EXTERNAL-IP → http://<IP>:8000
```

- Django pods run the image from ECR and connect to the **managed RDS** database
  (the in-cluster Postgres is disabled). Confirm the DB connection with
  `kubectl exec deploy/django-app-django -n default -- python manage.py showmigrations`.
- HPA showing `cpu: <unknown>` means **metrics-server** is missing — it is installed
  as an EKS managed addon in the `eks` module; re-run `terraform apply`.

## Teardown

Resources billed hourly — destroy immediately after verification.

Let Terraform destroy the in-cluster Helm releases FIRST, while the cluster is still
reachable. Do NOT `helm uninstall` them manually — that orphans Terraform state, and the
kubernetes/helm providers then fail with 401 against the (soon) unreachable cluster.

```bash
terraform destroy -target=module.argo_cd -target=module.jenkins
terraform destroy -target=module.rds   # DB depends on the VPC — destroy it before the VPC
terraform destroy -target=module.eks
terraform destroy -target=module.vpc -target=module.ecr

# Finally the state backend:
# comment out backend.tf → terraform init -migrate-state (state to local)
# empty the versioned S3 bucket, then:
terraform destroy
```
