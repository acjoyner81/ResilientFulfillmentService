output "vpc_id" {
  value = aws_vpc.lab.id
}

output "app_security_group_id" {
  value = aws_security_group.app.id
}

output "rds_security_group_id" {
  value = aws_security_group.rds.id
}

output "rds_endpoint" {
  value     = aws_db_instance.fulfillment.endpoint
  sensitive = true
}

output "ec2_instance_id" {
  value = aws_instance.app.id
}

output "ecr_repository_url" {
  value = aws_ecr_repository.fulfillment.repository_url
}
