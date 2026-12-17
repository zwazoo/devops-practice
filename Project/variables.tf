variable "use_aurora" {
  description = "If true, an Aurora cluster is created; otherwise a standard RDS instance"
  type        = bool
  default     = false
}

variable "db_password" {
  description = "Master password for the database. Provide via terraform.tfvars (gitignored) or the TF_VAR_db_password environment variable — never hardcode it"
  type        = string
  sensitive   = true
}
