# Database connection endpoint (RDS instance or Aurora writer endpoint)
output "endpoint" {
  description = "Application database connection endpoint"
  value       = var.use_aurora ? aws_rds_cluster.aurora[0].endpoint : aws_db_instance.standard[0].address
}

# Aurora reader endpoint (load-balances read queries across replicas). null for standard RDS.
output "reader_endpoint" {
  description = "Aurora cluster reader endpoint (null when use_aurora = false)"
  value       = var.use_aurora ? aws_rds_cluster.aurora[0].reader_endpoint : null
}

output "port" {
  description = "Database connection port"
  value       = var.use_aurora ? aws_rds_cluster.aurora[0].port : aws_db_instance.standard[0].port
}

output "db_name" {
  description = "Default database name"
  value       = var.db_name
}

output "security_group_id" {
  description = "Database security group ID"
  value       = aws_security_group.rds.id
}

output "subnet_group_name" {
  description = "DB subnet group name"
  value       = aws_db_subnet_group.default.name
}
