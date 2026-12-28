terraform {
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.82"
    }
  }

  # Configuración parcial: este repo es público, así que el bucket y la tabla se
  # pasan con -backend-config=backend.hcl (ver README.md).
  backend "s3" {}
}

provider "aws" {
  region              = var.aws_region
  profile             = var.aws_profile != "" ? var.aws_profile : null
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project     = "gotenberg"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
