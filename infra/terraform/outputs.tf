output "instance_id" {
  value = aws_instance.gotenberg.id
}

output "url" {
  description = "URL interna para los consumidores."
  value       = "http://${aws_network_interface.gotenberg.private_ip}:3000"
}

output "github_deploy_role_arn" {
  value = aws_iam_role.github_deploy.arn
}

output "deploy_document" {
  value = aws_ssm_document.deploy.name
}
