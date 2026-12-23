# Django Application

Dockerized Django web application (with Nginx and PostgreSQL for local
development). This is the application component of the final project. The code,
`Dockerfile` and `Jenkinsfile` live here; the infrastructure, Helm charts and
Argo CD configuration live elsewhere in the same repository (`Project/`).

In the deployed environment the app runs on EKS and connects to a managed
**RDS / Aurora** database — see the [root README](../../README.md) for the full
deploy flow. The `docker-compose.yaml` below is **for local development only** and
is not part of the AWS deployment.

## Structure

```
Project/Django/
├── app/                # Django project
│   ├── manage.py
│   ├── requirements.txt
│   └── mysite/         # settings.py, urls.py, wsgi.py, asgi.py
├── nginx/
│   └── default.conf    # local reverse proxy (compose only)
├── Dockerfile          # image build — build context is app/
├── Jenkinsfile         # CI pipeline: build → ECR push → update chart tag
└── docker-compose.yaml # local development stack (django + postgres + nginx)
```

## Local Development

```bash
cd Project/Django

# 1. Create a .env file (ignored by git) with the local DB credentials,
#    a Django SECRET_KEY and DEBUG enabled for development:
cat > .env <<EOF
POSTGRES_DB=django_db
POSTGRES_USER=django
POSTGRES_PASSWORD=change-me
POSTGRES_HOST=db
POSTGRES_PORT=5432
DJANGO_SECRET_KEY=$(openssl rand -base64 50)
DJANGO_DEBUG=True
EOF
# DJANGO_ALLOWED_HOSTS is optional locally — it defaults to localhost,127.0.0.1.

# 2. Build and start (django builds from ../Dockerfile with context app/):
docker compose up --build -d

# 3. Apply migrations (confirms the DB connection):
docker compose exec django python manage.py migrate
```

Then open:

- http://localhost:8000 — Django welcome page
- http://localhost:8000/admin — admin login
- http://localhost — same app through Nginx (port 80)

Tear down (with the Postgres volume):

```bash
docker compose down -v
```

## CI/CD Pipeline

Jenkins reads this `Jenkinsfile` from `Project/Django/` on the `final-project`
branch and polls every 5 minutes. Only changes under `Project/Django/` trigger a
build (a path filter ignores the chart tag-bump commit, so the pipeline does not
loop).

```
Push under Project/Django/
      │
      ▼
  Jenkins (EKS pod)
  ├── Kaniko: docker build (context app/) → ECR push (tag v1.0.<BUILD_NUMBER>)
  └── Git: bump tag in Project/charts/django-app/values.yaml → push
      │
      ▼
  Argo CD (watches final-project)
  └── Helm sync → Kubernetes Deployment updated
```

Stages:

1. **Resolve ECR Registry** — `aws-cli` container gets the account ID via EKS Pod
   Identity and writes ECR credentials to a shared volume
2. **Build & Push** — Kaniko reads those credentials, builds the image from
   `Project/Django/Dockerfile` (context `Project/Django/app`), pushes to ECR as
   `v1.0.<BUILD_NUMBER>`
3. **Update Chart Tag in Git** — `alpine/git` updates `image.repository` and `tag`
   in `Project/charts/django-app/values.yaml`, commits and pushes; Argo CD then
   syncs the new image

Requirements: Jenkins on EKS with a service account that has ECR push via Pod
Identity, and the `jenkins-github-creds` Kubernetes Secret (injected via JCasC —
never committed). See the [root README](../../README.md).
