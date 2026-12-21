variable "use_aurora" {
  description = "If true, provision an Aurora cluster (writer + readers); if false, a single standard RDS instance"
  type        = bool
  default     = false
}

variable "name" {
  description = "Base name for the DB instance/cluster and all derived resources (subnet group, SG, parameter groups)"
  type        = string
}

variable "db_name" {
  description = "Name of the default database created inside the engine"
  type        = string
}

variable "username" {
  description = "Master (admin) username for the database"
  type        = string
}

variable "password" {
  description = "Master (admin) password for the database"
  type        = string
  sensitive   = true
}

variable "instance_class" {
  description = "Compute/memory class for the DB instance(s), e.g. db.t3.micro, db.t3.medium, db.r6g.large. Aurora requires at least db.t3.medium (t3.micro is not supported)"
  type        = string
  default     = "db.t3.micro"
}

variable "backup_retention_period" {
  description = "Days to retain automated backups. Standard RDS: 0 disables backups; Aurora requires at least 1"
  type        = number
  default     = 7
}

variable "skip_final_snapshot" {
  description = "Skip the final snapshot on deletion. true for disposable/lab databases (clean destroy); set false in production to keep a snapshot"
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to every resource created by the module"
  type        = map(string)
  default     = {}
}

variable "vpc_id" {
  description = "ID of the VPC where the database and its security group are created"
  type        = string
}

variable "subnet_private_ids" {
  description = "Private subnet IDs; used for the subnet group when publicly_accessible = false"
  type        = list(string)
}

variable "subnet_public_ids" {
  description = "Public subnet IDs; used for the subnet group when publicly_accessible = true"
  type        = list(string)
}

variable "publicly_accessible" {
  description = "Whether the database is reachable from the internet (true = public subnets, false = private only)"
  type        = bool
  default     = false
}

variable "multi_az" {
  description = "Enable Multi-AZ standby replica for a standard RDS instance (ignored by Aurora, which is multi-AZ by design)"
  type        = bool
  default     = false
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to reach the database port. No default on purpose — the caller must explicitly scope access (e.g. the VPC/app CIDR)"
  type        = list(string)
}

variable "db_port" {
  description = "Database port opened in the security group and used by the instance (5432 for PostgreSQL, 3306 for MySQL/MariaDB)"
  type        = number
  default     = 5432
}

variable "storage_encrypted" {
  description = "Encrypt database storage at rest (default AWS-managed KMS key). Keep true in production"
  type        = bool
  default     = true
}

variable "engine" {
  description = "Engine for the standard RDS instance: postgres, mysql, mariadb, etc."
  type        = string
  default     = "postgres"
}

variable "engine_version" {
  description = "Engine version for the standard RDS instance, e.g. 17.12 for PostgreSQL"
  type        = string
  default     = "17.12" # keep in sync with parameter_group_family_rds (postgres17)
}

variable "allocated_storage" {
  description = "Storage size in GB for the standard RDS instance (required for non-Aurora)"
  type        = number
  default     = 20
}

variable "parameter_group_family_rds" {
  description = "Parameter group family for the standard RDS engine, e.g. postgres17, mysql8.0"
  type        = string
  default     = "postgres17"
}

variable "engine_cluster" {
  description = "Aurora engine: aurora-postgresql or aurora-mysql"
  type        = string
  default     = "aurora-postgresql"
}

variable "engine_version_cluster" {
  description = "Aurora engine version, e.g. 17.12 (must be a version Aurora officially supports)"
  type        = string
  default     = "17.12"
}

variable "aurora_instance_count" {
  description = "Total number of Aurora instances to create (1 writer + the rest as read replicas). Minimum 1"
  type        = number
  default     = 2

  validation {
    condition     = var.aurora_instance_count >= 1 && floor(var.aurora_instance_count) == var.aurora_instance_count
    error_message = "aurora_instance_count must be a positive integer (at least 1 for the writer)."
  }
}

variable "parameter_group_family_aurora" {
  description = "Aurora parameter group family, must match the engine version, e.g. aurora-postgresql17"
  type        = string
  default     = "aurora-postgresql17"
}

variable "parameters" {
  description = "Cluster-level engine parameters (RDS parameter group / Aurora cluster parameter group), e.g. max_connections, log_statement"
  type        = map(string)
  default = {
    max_connections = "200"
    log_statement   = "all"
  }
}

variable "instance_parameters" {
  description = "Instance-level engine parameters, e.g. work_mem. For Aurora they go into a separate DB (instance) parameter group; for standard RDS they are merged into the single parameter group"
  type        = map(string)
  default = {
    work_mem = "4096"
  }
}
