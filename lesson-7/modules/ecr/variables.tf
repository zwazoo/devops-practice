variable "ecr_name" {
  description = "Назва ECR-репозиторію"
  type        = string
}

variable "scan_on_push" {
  description = "Вмикає автоматичне сканування образів при завантаженні"
  type        = bool
  default     = true
}
