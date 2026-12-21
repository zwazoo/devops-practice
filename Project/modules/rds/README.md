# RDS / Aurora module

Reusable module that provisions **either** a standard Amazon RDS instance **or**
an Aurora cluster from the same code, controlled by the `use_aurora` flag. In
both modes it also creates a **DB Subnet Group**, a **Security Group**, and a
**Parameter Group**.

| `use_aurora` | What gets created                                                                                   |
| ------------ | --------------------------------------------------------------------------------------------------- |
| `false`      | one `aws_db_instance` + `aws_db_parameter_group`                                                    |
| `true`       | `aws_rds_cluster` + 1 writer + N read replicas + cluster parameter group + instance parameter group |

## Usage

```hcl
module "rds" {
  source = "./modules/rds"

  name       = "myapp-db"
  use_aurora = false

  # Standard RDS
  engine                     = "postgres"
  engine_version             = "17.12"
  parameter_group_family_rds = "postgres17"

  # Aurora (used when use_aurora = true)
  engine_cluster                = "aurora-postgresql"
  engine_version_cluster        = "17.12"
  parameter_group_family_aurora = "aurora-postgresql17"
  aurora_instance_count         = 2

  # Common
  instance_class     = "db.t3.medium"
  allocated_storage  = 20
  db_name            = "myapp"
  username           = "postgres"
  password           = var.db_password
  subnet_private_ids = module.vpc.private_subnet_ids
  subnet_public_ids  = module.vpc.public_subnet_ids
  vpc_id             = module.vpc.vpc_id
  allowed_cidr_blocks = ["10.0.0.0/16"] # scope DB access to the VPC

  # Cluster-level params (RDS group / Aurora cluster group)
  parameters = {
    max_connections = "200"
    log_statement   = "all"
  }

  # Instance-level params (Aurora instance group; merged into the RDS group)
  instance_parameters = {
    work_mem = "4096"
  }
}
```

> **Aurora splits parameters into two groups.** Cluster-level parameters
> (`max_connections`, `log_statement`) live in the cluster parameter group,
> while instance-level ones (`work_mem`) must live in a DB (instance) parameter
> group — so the module keeps `parameters` and `instance_parameters` separate.
> For standard RDS both maps are merged into the single parameter group.

`use_aurora` is wired to a root variable, so the type can be switched without
editing `main.tf`:

```bash
terraform apply                      # standard RDS (default)
terraform apply -var use_aurora=true # Aurora cluster
```

> ⚠️ **Switching `use_aurora` on an existing deployment destroys the current
> database and creates new resources of the other type — data is NOT migrated.**
> With the default `skip_final_snapshot = true` the data is lost. Back up first.

### MySQL instead of PostgreSQL

The defaults target PostgreSQL. For MySQL, override the engine, family, port, and
parameters (`log_statement` / `work_mem` are PostgreSQL-only):

```hcl
engine                     = "mysql"
engine_version             = "8.0"
parameter_group_family_rds = "mysql8.0"
db_port                    = 3306

parameters          = { max_connections = "200" }
instance_parameters = {}
```

## How to change the database type, engine or instance class

| Goal                      | What to set                                                                              |
| ------------------------- | ---------------------------------------------------------------------------------------- |
| Switch RDS ⇄ Aurora       | `use_aurora = true` / `false`                                                            |
| Change RDS engine         | `engine` + matching `engine_version` and `parameter_group_family_rds`                    |
| Change Aurora engine      | `engine_cluster` + matching `engine_version_cluster` and `parameter_group_family_aurora` |
| Resize compute            | `instance_class`                                                                         |
| Change storage (RDS only) | `allocated_storage`                                                                      |
| Add Aurora read replicas  | `aurora_instance_count` (1 writer + N−1 readers)                                         |
| HA for standard RDS       | `multi_az = true`                                                                        |
| Tune engine parameters    | `parameters` (cluster-level) / `instance_parameters` (instance-level)                    |

> Engine version and parameter-group family must match: `engine_version = "17.12"`
> → `parameter_group_family_rds = "postgres17"`.

## Variables

| Name                            | Type           | Default                            | Description                                                                      |
| ------------------------------- | -------------- | ---------------------------------- | -------------------------------------------------------------------------------- |
| `use_aurora`                    | `bool`         | `false`                            | `true` → Aurora cluster, `false` → single RDS instance                           |
| `name`                          | `string`       | required                           | Base name for the DB and derived resources                                       |
| `db_name`                       | `string`       | required                           | Default database name                                                            |
| `username`                      | `string`       | required                           | Master username                                                                  |
| `password`                      | `string`       | required                           | Master password (sensitive)                                                      |
| `instance_class`                | `string`       | `db.t3.micro`                      | Compute/memory class (Aurora needs ≥ db.t3.medium)                               |
| `backup_retention_period`       | `number`       | `7`                                | Backup retention days (RDS: 0 disables; Aurora: min 1)                           |
| `skip_final_snapshot`           | `bool`         | `true`                             | Skip final snapshot on destroy (`false` in production)                           |
| `storage_encrypted`             | `bool`         | `true`                             | Encrypt storage at rest (AWS-managed KMS key)                                    |
| `tags`                          | `map(string)`  | `{}`                               | Tags for all resources                                                           |
| `vpc_id`                        | `string`       | required                           | VPC for the DB and security group                                                |
| `subnet_private_ids`            | `list(string)` | required                           | Private subnets (when not public)                                                |
| `subnet_public_ids`             | `list(string)` | required                           | Public subnets (when public)                                                     |
| `publicly_accessible`           | `bool`         | `false`                            | Expose DB to the internet                                                        |
| `allowed_cidr_blocks`           | `list(string)` | required                           | CIDR blocks allowed to reach the DB port (no open default — scope it explicitly) |
| `db_port`                       | `number`       | `5432`                             | DB port (5432 Postgres, 3306 MySQL/MariaDB) — used by the SG and the instance    |
| `multi_az`                      | `bool`         | `false`                            | Multi-AZ standby for standard RDS                                                |
| `engine`                        | `string`       | `postgres`                         | Standard RDS engine                                                              |
| `engine_version`                | `string`       | `17.12`                            | Standard RDS engine version                                                      |
| `allocated_storage`             | `number`       | `20`                               | Storage in GB (RDS only)                                                         |
| `parameter_group_family_rds`    | `string`       | `postgres17`                       | RDS parameter group family                                                       |
| `engine_cluster`                | `string`       | `aurora-postgresql`                | Aurora engine                                                                    |
| `engine_version_cluster`        | `string`       | `17.12`                             | Aurora engine version                                                            |
| `aurora_instance_count`         | `number`       | `2`                                | Total Aurora instances (1 writer + readers)                                      |
| `parameter_group_family_aurora` | `string`       | `aurora-postgresql17`              | Aurora parameter group family                                                    |
| `parameters`                    | `map(string)`  | `max_connections`, `log_statement` | Cluster-level engine parameters                                                  |
| `instance_parameters`           | `map(string)`  | `work_mem`                         | Instance-level engine parameters (separate group for Aurora)                     |

## Outputs

| Name                | Description                                 |
| ------------------- | ------------------------------------------- |
| `endpoint`          | DB endpoint (RDS instance or Aurora writer) |
| `reader_endpoint`   | Aurora reader endpoint (`null` for RDS)     |
| `port`              | DB connection port                          |
| `db_name`           | Default database name                       |
| `security_group_id` | Database security group ID                  |
| `subnet_group_name` | DB subnet group name                        |
