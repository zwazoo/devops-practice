# Django Application

Dockerized Django web application with Nginx and PostgreSQL. Intended to be built and deployed via a CI/CD pipeline defined in the `Jenkinsfile`.

## Local Development

```bash
cp .env.example .env   # fill in DB credentials
docker-compose up --build
```

The application is available at **http://localhost**.

## Structure

```
.
├── django/
│   ├── Dockerfile
│   ├── manage.py
│   ├── requirements.txt
│   └── mysite/
├── nginx/
│   └── default.conf
├── docker-compose.yml
├── Jenkinsfile         # CI pipeline: build → ECR push → update infra chart tag
└── .env.example
```

## CI/CD

The `Jenkinsfile` defines a Jenkins pipeline that runs inside the Kubernetes cluster:

1. **Build & Push** — Kaniko builds the Docker image and pushes it to Amazon ECR with tag `v1.0.<BUILD_NUMBER>`
2. **Update chart** — clones the infrastructure repository, updates the Helm chart image tag in `values.yaml`, and pushes the change

Argo CD in the infrastructure repository picks up the tag change and rolls out the new image automatically.

> Infrastructure code (Terraform, Helm charts, Argo CD config) lives in a separate repository.

> **Note — single-repo branch strategy:** In this project, two branches of the same repository simulate a two-repo GitOps setup: `lesson-4` acts as the application repository and `lesson-8-9` acts as the infrastructure repository. In production, these would be separate repositories with separate access controls, credentials, and webhooks per team.
