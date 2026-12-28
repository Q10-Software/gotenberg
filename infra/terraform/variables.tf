variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "aws_profile" {
  description = "Perfil local de AWS. Vacío para usar las credenciales del entorno."
  type        = string
  default     = ""
}

variable "aws_account_id" {
  description = "Cuenta esperada; evita aplicar en la cuenta equivocada."
  type        = string
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "vpc_name" {
  description = "Tag Name de la VPC."
  type        = string
}

variable "subnet_name" {
  description = "Tag Name de la subnet privada."
  type        = string
}

variable "client_security_group_name" {
  description = "Security group de los servidores que consumen Gotenberg."
  type        = string
}

variable "client_cidr_blocks" {
  description = "Rangos de otras redes que consumen Gotenberg (CIDR => descripción)."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for cidr in keys(var.client_cidr_blocks) : can(cidrhost(cidr, 0)) && !endswith(cidr, "/0")])
    error_message = "Cada clave debe ser un CIDR válido y no puede abrir el puerto a cualquier origen."
  }
}

variable "secretsmanager_endpoint_security_group_name" {
  description = "Security group del endpoint de Secrets Manager de la VPC."
  type        = string
}

variable "secret_name" {
  description = "Secreto con la contraseña de basic auth (ya existe)."
  type        = string
}

variable "basic_auth_username" {
  type = string
}

variable "ecr_repository" {
  description = "Repositorio de ECR (ya existe)."
  type        = string
  default     = "gotenberg"
}

variable "initial_image" {
  description = "Tag o digest (sha256:...) del primer arranque. Después lo administra el pipeline."
  type        = string
}

variable "instance_type" {
  type    = string
  default = "t3.medium"
}

variable "github_subjects" {
  description = "Claims sub de GitHub OIDC autorizados a desplegar."
  type        = list(string)
}
