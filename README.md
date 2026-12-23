# CI/CD Pipeline: Jenkins + Argo CD on AWS EKS

Full CI/CD pipeline for a Django application on Kubernetes. Terraform provisions the infrastructure (EKS, ECR, VPC). Jenkins builds and pushes Docker images to ECR and updates the Helm chart tag in Git. Argo CD watches the Git repository and automatically syncs the cluster state.

> **Mono-repository layout (`final-project` branch):** Everything lives in this repository — the Django application (`Project/Django/`), the Terraform infrastructure, the Helm charts and the Argo CD configuration. Jenkins builds the app from `Project/Django/` and commits the new image tag back into the Helm chart in this same repo. A path filter (`includedRegions: Project/Django/.*`) stops that tag-bump commit from re-triggering a build (see [Notes on the repository structure](#notes-on-the-repository-structure)).

## AWS Infrastructure

```
                              Internet
                                 │
┌─ VPC devops-lab 10.0.0.0/16 ── us-east-1a / 1b / 1c ───────────────────────┐
│                                │                                           │
│                        Internet Gateway                                    │
│                                │                                           │
│  Public subnets  10.0.1.0/24, 10.0.2.0/24, 10.0.3.0/24                     │
│    ├── NAT Gateway (Elastic IP) ── outbound internet for private subnets   │
│    └── LoadBalancer (created by the django-app Service)                    │
│                                │                                           │
│  Private subnets 10.0.4.0/24, 10.0.5.0/24, 10.0.6.0/24                     │
│    ├── EKS node group (worker nodes)                                       │
│    │     ├── default:    Django pods (HPA 2–6)                             │
│    │     ├── jenkins:    Jenkins + Kaniko agents ── push ──► ECR           │
│    │     ├── argocd:     Argo CD ── pulls Git ── syncs Helm chart          │
│    │     └── monitoring: Prometheus + Grafana                              │
│    └── RDS PostgreSQL / Aurora (SG: port 5432 from VPC CIDR only)          │
└────────────────────────────────────────────────────────────────────────────┘

Outside the VPC: EKS control plane (managed by AWS), ECR repository django-app,
S3 bucket + DynamoDB table (Terraform state and locking), IAM roles focc-* (Pod Identity).
```

## CI/CD Flow

```
Developer push
      │
      ▼
  Jenkins (EKS pod)
  ├── Kaniko: docker build → ECR push
  └── Git container: update values.yaml tag → push to final-project
      │
      ▼
  Argo CD (watches Git)
  └── Helm sync → Kubernetes Deployment updated
```

## Project Structure

```
.
├── README.md
└── Project/
    ├── main.tf        # AWS + Helm providers, all module connections
    ├── backend.tf     # S3 backend + DynamoDB state locking
    ├── outputs.tf     # Aggregated outputs
    ├── Django/           # Django application (migrated in from the former app repo)
    │   ├── app/          # Django project: manage.py, requirements.txt, mysite/
    │   ├── Dockerfile    # image build (build context = app/)
    │   ├── Jenkinsfile   # CI pipeline definition (Jenkins reads it from here)
    │   ├── docker-compose.yaml  # local development only (not part of the deployment)
    │   └── README.md     # application-level docs (local dev, pipeline)
    ├── modules/
    │   ├── s3-backend/    # S3 bucket + DynamoDB for Terraform state
    │   ├── vpc/           # VPC, subnets, IGW, NAT Gateway, route tables
    │   ├── ecr/           # Elastic Container Registry
    │   ├── eks/           # EKS cluster, node group, EBS CSI driver, metrics-server, Pod Identity
    │   ├── rds/           # Reusable RDS / Aurora module (subnet group, SG, parameter group)
    │   ├── jenkins/       # Jenkins via Helm: StorageClass, ServiceAccount, Pod Identity, JCasC
    │   ├── argo_cd/       # Argo CD via Helm + Application + Repository secrets
    │   │   └── charts/    # Helm chart that creates Argo CD Application CRDs
    │   └── monitoring/    # Prometheus + Grafana via Helm (datasource + dashboards as code)
    └── charts/
        └── django-app/    # Django Helm chart (Deployment, Service, ConfigMap, HPA)
```

## Notes on the repository structure

The layout follows the required structure, with a few deliberate, documented
deviations (all acceptable as long as they are explained):

- **Django lives inside the repo (`Project/Django/`).** Earlier homeworks used a
  two-repository GitOps setup (a separate `django-app` repo); for the final project
  the application was migrated into this repo so the submission is self-contained
  and matches the required structure. The CI/CD model is now mono-repo (see the note
  on the path filter above). `app/mysite/` keeps its original package name.
- **State bootstrap is a separate first step** (`modules/s3-backend`). The S3 bucket
  and DynamoDB lock table that hold the Terraform state cannot exist before the
  first `terraform apply`, so they are created first with the remote backend
  disabled, then the state is migrated into them (Step 1 below).
- **Extra files in `modules/eks/`** (`aws_ebs_csi_driver.tf`, Pod Identity, the
  metrics-server addon) are not in the required structure. They are required for this
  account: Pod Identity replaces IRSA for ECR push without static keys, and
  metrics-server makes the HPA work.
- **`modules/argo_cd/argocd.tf`** is named after what it contains (the Argo CD Helm
  release), rather than the `jenkins.tf` name the required structure shows under
  `argo_cd/`. The file name does not affect behavior.
- **Monitoring** (Prometheus + Grafana) is deployed into the `monitoring` namespace
  via a dedicated `modules/monitoring/` Helm module (two `helm_release`s, consistent
  with the `jenkins/` and `argo_cd/` modules). The required structure lists no
  `modules/monitoring/`, but a module, a `kube-prometheus-stack` release, or inline
  resources are all valid. See Step 10 below.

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
  --from-literal=repo=devops-practice \
  -n jenkins
```

> `repo` is **this** repository (`devops-practice`), not a separate app repo —
> Jenkins now builds the Django app and reads its `Jenkinsfile` from
> `Project/Django/` on the `final-project` branch.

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

Django connects to the managed **RDS / Aurora** database (the in-cluster Postgres is disabled). Create the credentials Secret before the first Argo CD sync — the values must match the RDS master user (`django`) and the same password you pass to Terraform via `TF_VAR_db_password`. The Secret also carries Django's `SECRET_KEY` (read from the environment in `settings.py`, never committed):

```bash
# Generate a fresh Django SECRET_KEY (works in CloudShell):
DJANGO_SECRET_KEY=$(openssl rand -base64 50)

kubectl create secret generic django-secret \
  --from-literal=POSTGRES_USER=django \
  --from-literal=POSTGRES_PASSWORD=YOUR_DB_PASSWORD \
  --from-literal=DJANGO_SECRET_KEY="$DJANGO_SECRET_KEY" \
  -n default
```

> The Deployment injects every key of `django-secret` as an env var (`envFrom.secretRef`),
> so `DJANGO_SECRET_KEY` reaches the app automatically — no chart change needed.

## Step 6 — Apply Jenkins, Argo CD, Monitoring and the Database

```bash
cd Project
export TF_VAR_db_password='YOUR_DB_PASSWORD'   # same value as the django-secret
terraform apply                                # add -var use_aurora=true for Aurora
```

This deploys Jenkins (which reads the secret from Step 5), Argo CD, the Prometheus + Grafana monitoring stack, and the RDS / Aurora database.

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

> **Accessing the web UIs from AWS CloudShell.** The services below are `ClusterIP`
> and are meant to be reached with `kubectl port-forward` — which works when `kubectl`
> runs on your own machine (browser and port-forward share `localhost`). **AWS CloudShell
> has no web preview**, so a port-forward there isn't reachable from the browser. When
> deploying from CloudShell, temporarily expose a service instead:
> `kubectl patch svc <name> -n <ns> -p '{"spec":{"type":"LoadBalancer"}}'`, open its
> `EXTERNAL-IP`, and it is removed again at teardown. The committed code stays `ClusterIP`.

## Step 7 — Verify Jenkins

Jenkins runs as a **ClusterIP** service (no public exposure) — reach it with port-forward:

```bash
# Get admin password
kubectl get secret jenkins -n jenkins \
  -o jsonpath='{.data.jenkins-admin-password}' | base64 -d && echo

# Port-forward the UI
kubectl port-forward svc/jenkins 8080:80 -n jenkins

# Open in browser: http://localhost:8080
# Login: admin / <password from above>
```

Trigger the `seed-job` manually on first run — it creates the `django-docker` pipeline:

1. Open Jenkins UI → `seed-job` → **Build Now**
2. If the build fails with _"script not yet approved"_, go to **Manage Jenkins → In-process Script Approval** and approve the pending script, then re-run
3. After `seed-job` succeeds, the `django-docker` pipeline appears — run it via **Build Now**

After that, every push under `Project/Django/` on the `final-project` branch triggers it automatically (Jenkins polls every 5 minutes). Commits that touch only the Helm chart — such as the tag bump below — are ignored by the path filter, so the pipeline does not loop.

The pipeline does:

1. `Kaniko` builds the Docker image from `Project/Django/Dockerfile` (context `Project/Django/app`)
2. Pushes to ECR with tag `v1.0.<BUILD_NUMBER>`
3. `alpine/git` clones this repo (`final-project` branch), updates `Project/charts/django-app/values.yaml` → `tag: v1.0.<BUILD_NUMBER>`, commits and pushes

> **Reproducing in another account/repo:** several values are specific to this
> environment — `INFRA_REPO` in `Project/Django/Jenkinsfile`, the `repo` key of the
> `jenkins-github-creds` Secret, `repoURL`/`targetRevision` in the Argo CD chart, the
> state bucket in `backend.tf`, and the `focc-*` IAM role names. Change these to match
> your own GitHub repo, AWS account and IAM roles before deploying.

## Step 8 — Verify Argo CD

Argo CD server also runs as **ClusterIP** — reach it with port-forward:

```bash
# Get initial admin password
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d && echo

# Port-forward the UI
kubectl port-forward svc/argo-cd-argocd-server 8081:443 -n argocd
```

Open the UI: **https://localhost:8081** — login with `admin` and the password above.

The `django-app` Application should show **Synced / Healthy**. After Jenkins pushes a new tag, Argo CD detects the Git change and automatically rolls out the new image.

## Step 9 — Verify the Application

```bash
kubectl get pods -n default                    # django-app-django 1/1 Running, no "db" pod
kubectl get hpa -n default                     # cpu: X%/70% (not <unknown>)
kubectl get svc -n default django-app-django   # EXTERNAL-IP → http://<EXTERNAL-IP>/version/
```

- The Service listens on **port 80** and forwards to the container's port 8000, so the
  URL has no port. `DEBUG` is off in the cluster: `/` returns a plain 404 (no route there),
  `/version/` and `/admin/` are the app's routes. Admin pages render without CSS, because
  `runserver` does not serve static files when `DEBUG` is off.

- Django pods run the image from ECR and connect to the **managed RDS** database
  (the in-cluster Postgres is disabled). Confirm the DB connection with
  `kubectl exec deploy/django-app-django -n default -- python manage.py showmigrations`.
- HPA showing `cpu: <unknown>` means **metrics-server** is missing — it is installed
  as an EKS managed addon in the `eks` module; re-run `terraform apply`.

### Demonstrate autoscaling under load

The HPA scales the Deployment between `minReplicas: 2` and `maxReplicas: 6` at 70% CPU.
Drive CPU up and watch it add pods.

```bash
# Terminal 1 — watch the HPA and replica count react:
kubectl get hpa -n default -w

# Terminal 2 — generate load from inside the cluster against the app service
# (port 80). Run it a minute or two; start a second copy if CPU climbs slowly:
kubectl run load-gen -n default --rm -it --restart=Never --image=busybox -- \
  /bin/sh -c "while true; do wget -q -O- http://django-app-django/version/ >/dev/null; done"
```

As CPU crosses 70% the `REPLICAS` column climbs toward 6 (`kubectl get pods -n default`
shows the new pods). Stop the load (Ctrl-C — the `--rm` pod is removed) and the HPA
scales back down to 2 after its cooldown (a few minutes). Capture this as evidence of
the autoscaling criterion.

## Step 10 — Verify Monitoring (Prometheus + Grafana)

The `monitoring` module deploys Prometheus and Grafana (via Helm) into the
`monitoring` namespace as part of `terraform apply`. Grafana already has Prometheus
wired as its data source and a couple of dashboards pre-loaded — no manual UI setup.

```bash
kubectl get all -n monitoring   # prometheus-server, prometheus-alertmanager,
                                # prometheus-node-exporter, grafana, ... all Running
```

**Prometheus** — check that targets are being scraped:

```bash
kubectl port-forward svc/prometheus-server 9090:80 -n monitoring
# open http://localhost:9090  →  Status → Target health  (targets should be UP)
```

**Grafana** — view the dashboards:

```bash
# Retrieve the auto-generated admin password (nothing is stored in code):
kubectl get secret -n monitoring grafana -o jsonpath="{.data.admin-password}" | base64 --decode; echo

kubectl port-forward svc/grafana 3000:80 -n monitoring
# open http://localhost:3000  →  login admin / <password above>
# Dashboards → "Node Exporter Full" / "Kubernetes cluster monitoring" show live metrics
```

Terraform also prints these commands as outputs (`grafana_port_forward_cmd`,
`prometheus_port_forward_cmd`, `grafana_admin_password_cmd`).

> The service names (`prometheus-server`, `grafana`) and port-forward commands match
> the required structure. Dashboards are downloaded from grafana.com at pod startup
> (EKS nodes reach the internet via the NAT gateway); if a download fails, import IDs
> **1860** and **315** from the Grafana UI instead.

## Teardown

Resources billed hourly — destroy immediately after verification.

The Django **Service is a LoadBalancer** created by Argo CD (not by Terraform), so it has
its own AWS ELB that Terraform doesn't track. Remove it first — otherwise the orphaned ELB
keeps ENIs in the subnets and blocks the VPC from being destroyed:

```bash
# Delete the Argo CD app so it cascades to the Django Service (and its ELB):
kubectl delete application django-app -n argocd --ignore-not-found
# Belt-and-braces — make sure the LoadBalancer Service is gone:
kubectl delete svc django-app-django -n default --ignore-not-found
```

Then let Terraform destroy the in-cluster Helm releases FIRST, while the cluster is still
reachable. Do NOT `helm uninstall` them manually — that orphans Terraform state, and the
kubernetes/helm providers then fail with 401 against the (soon) unreachable cluster.

```bash
terraform destroy -target=module.argo_cd -target=module.jenkins -target=module.monitoring
terraform destroy -target=module.rds   # DB depends on the VPC — destroy it before the VPC
terraform destroy -target=module.eks
terraform destroy -target=module.vpc -target=module.ecr

# Finally the state backend:
# comment out backend.tf → terraform init -migrate-state (state to local)
# empty the versioned S3 bucket, then:
terraform destroy
```
