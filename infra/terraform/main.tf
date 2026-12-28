# ECR y el secreto ya existían y los usa también el servidor anterior: se leen,
# no se administran desde aquí.
data "aws_ecr_repository" "gotenberg" {
  name = var.ecr_repository
}

data "aws_secretsmanager_secret" "basic_auth" {
  name = var.secret_name
}

data "aws_vpc" "this" {
  tags = { Name = var.vpc_name }
}

data "aws_subnet" "private" {
  vpc_id = data.aws_vpc.this.id
  tags   = { Name = var.subnet_name }
}

data "aws_security_group" "client" {
  vpc_id = data.aws_vpc.this.id
  name   = var.client_security_group_name
}

data "aws_security_group" "secretsmanager_endpoint" {
  vpc_id = data.aws_vpc.this.id
  name   = var.secretsmanager_endpoint_security_group_name
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  name         = "gotenberg-${var.environment}-private"
  ecr_registry = split("/", data.aws_ecr_repository.gotenberg.repository_url)[0]

  # replace(): un checkout en Windows puede traer CRLF y romper los scripts.
  compose_file  = replace(file("${path.module}/files/compose.yaml"), "\r\n", "\n")
  deploy_script = replace(file("${path.module}/files/deploy.sh"), "\r\n", "\n")
}

# --- Red ---------------------------------------------------------------------

resource "aws_security_group" "gotenberg" {
  name        = "${local.name}-sg"
  description = "Gotenberg en subnet privada"
  vpc_id      = data.aws_vpc.this.id
  tags        = { Name = "${local.name}-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "from_client" {
  security_group_id            = aws_security_group.gotenberg.id
  description                  = "API de Gotenberg desde sus consumidores"
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
  referenced_security_group_id = data.aws_security_group.client.id
}

# Consumidores de otras cuentas: llegan por Transit Gateway y se permiten por rango.
resource "aws_vpc_security_group_ingress_rule" "from_client_cidr" {
  for_each = var.client_cidr_blocks

  security_group_id = aws_security_group.gotenberg.id
  description       = each.value
  ip_protocol       = "tcp"
  from_port         = 3000
  to_port           = 3000
  cidr_ipv4         = each.key
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.gotenberg.id
  description       = "ECR, SSM, Secrets Manager y recursos remotos de los documentos"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# Sin esta regla el servidor no puede leer la contraseña al arrancar.
resource "aws_vpc_security_group_ingress_rule" "secretsmanager_from_gotenberg" {
  security_group_id            = data.aws_security_group.secretsmanager_endpoint.id
  description                  = "HTTPS desde Gotenberg"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.gotenberg.id
}

# Interfaz aparte: conserva la IP privada aunque se reemplace la instancia.
resource "aws_network_interface" "gotenberg" {
  subnet_id       = data.aws_subnet.private.id
  security_groups = [aws_security_group.gotenberg.id]
  description     = local.name
  tags            = { Name = local.name }
}

# --- Permisos de la instancia ------------------------------------------------

resource "aws_iam_role" "instance" {
  name = "${local.name}-ec2"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "instance" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
  ])
  role       = aws_iam_role.instance.name
  policy_arn = each.value
}

resource "aws_iam_role_policy" "read_secret" {
  name = "read-basic-auth-secret"
  role = aws_iam_role.instance.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = data.aws_secretsmanager_secret.basic_auth.arn
    }]
  })
}

resource "aws_iam_instance_profile" "instance" {
  name = "${local.name}-ec2"
  role = aws_iam_role.instance.name
}

# --- Servidor ----------------------------------------------------------------

# Imagen desplegada. El pipeline la actualiza tras cada despliegue correcto, para
# que una instancia recreada arranque con la última versión buena.
resource "aws_ssm_parameter" "image" {
  name  = "/gotenberg/${var.environment}/image"
  type  = "String"
  value = var.initial_image

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_instance" "gotenberg" {
  ami                         = data.aws_ssm_parameter.al2023.insecure_value
  instance_type               = var.instance_type
  iam_instance_profile        = aws_iam_instance_profile.instance.name
  user_data_replace_on_change = true

  user_data = replace(templatefile("${path.module}/files/user_data.sh.tftpl", {
    aws_region          = var.aws_region
    ecr_registry        = local.ecr_registry
    ecr_repository      = var.ecr_repository
    secret_name         = var.secret_name
    basic_auth_username = var.basic_auth_username
    image_parameter     = aws_ssm_parameter.image.name
    compose_b64         = base64encode(local.compose_file)
    deploy_b64          = base64encode(local.deploy_script)
  }), "\r\n", "\n")

  network_interface {
    network_interface_id = aws_network_interface.gotenberg.id
    device_index         = 0
  }

  # hop limit 1: el contenedor no alcanza las credenciales del rol.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 30
    encrypted   = true
    tags        = { Name = local.name }
  }

  tags = { Name = local.name }

  lifecycle {
    # Una AMI nueva no debe reemplazar el servidor de producción por sorpresa.
    ignore_changes = [ami]
  }

  depends_on = [
    aws_iam_role_policy.read_secret,
    aws_iam_role_policy_attachment.instance,
    aws_vpc_security_group_egress_rule.all,
    aws_vpc_security_group_ingress_rule.secretsmanager_from_gotenberg,
  ]
}
