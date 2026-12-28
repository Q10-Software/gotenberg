# Gotenberg de Q10: servidor en subnet privada

EC2 sin IP pública que corre la imagen de este fork con Docker Compose. Solo
recibe el puerto 3000 desde el security group de sus consumidores y desde los
rangos de `client_cidr_blocks`, y se administra por SSM.

**Este repo es público.** No subir IDs, IPs, cuentas ni nombres de recursos:
`backend.hcl` y `*.tfvars` están en `.gitignore`. Las copias del equipo están en
el bucket del state, en `services/gotenberg/prod/config/`.

## Infraestructura (siempre en local)

```bash
cd infra/terraform
# copiar aquí backend.hcl y prod.auto.tfvars desde el bucket del state
terraform init -backend-config=backend.hcl
terraform plan -out=prod.tfplan
terraform apply prod.tfplan
```

- ECR y el secreto de basic auth ya existían: se leen, no se administran aquí.
- La IP privada vive en una interfaz aparte y se conserva si se reemplaza la instancia.
- Cambiar `files/` reemplaza la instancia: hay corte mientras arranca. Revisar el plan.
- La AMI está en `ignore_changes`. Para actualizarla: `terraform apply -replace=aws_instance.gotenberg`.

## Despliegue de la imagen

Workflow **Q10 Deploy**, manual y solo desde `main`:

- Sin parámetro, construye el commit actual, lo prueba, lo publica como
  `sha-<12>` y lo despliega.
- Con `image` (`sha-...` o `sha256:...`) despliega una imagen que ya está en ECR.
  Sirve para volver atrás.

Si la imagen nueva no queda sana, `deploy.sh` vuelve sola a la anterior. Hay un
corte de unos segundos mientras se recrea el contenedor.

Necesita el environment `prod` de GitHub con el secreto `AWS_DEPLOY_ROLE_ARN`
(output `github_deploy_role_arn`).

Para rotar la contraseña: actualizar el secreto y volver a desplegar la misma imagen.
