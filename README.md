# DevOps Lab

A collection of practical DevOps scripts, configurations, and automation tools.

## Topics

- Linux administration
- Bash scripting
- Docker and containerization
- Infrastructure as Code (Terraform)
- Kubernetes (EKS)
- CI/CD pipelines (Jenkins)
- GitOps (Argo CD)
- Databases (RDS / Aurora)
- Monitoring & observability (Prometheus, Grafana)

Each topic is organized into a separate Git branch.

## Branches

- `lesson-3` — Linux Administration: Bash script to install Docker, Docker Compose, Python, and Django
- `lesson-4` — Docker: Dockerized Django + PostgreSQL + Nginx with Docker Compose
- `lesson-5` — Terraform: AWS infrastructure with S3 backend, VPC, and ECR using Terraform modules
- `lesson-7` — Kubernetes: EKS cluster with Helm chart for Django app (Deployment, Service, HPA, ConfigMap)
- `lesson-8-9` — CI/CD: Jenkins + Kaniko → ECR + Argo CD GitOps sync on EKS (Terraform-managed)
- `lesson-db-module` — Database: reusable Terraform module for standard RDS **or** Aurora (one toggle), wired as the Django app's managed database
- `final-project` — Final Project: full DevOps stack on AWS (VPC, EKS, ECR, RDS/Aurora, Jenkins, Argo CD, Prometheus + Grafana) in a single mono-repo
