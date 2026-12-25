resource "aws_db_subnet_group" "lab" {
  name       = var.db_subnet_group_name
  subnet_ids = aws_subnet.private[*].id
}

resource "aws_db_instance" "fulfillment" {
  identifier     = "fulfillment"
  engine         = "postgres"
  engine_version = var.db_engine_version
  instance_class = "db.t3.micro"

  allocated_storage = 20
  storage_type      = "gp2"

  db_name  = var.db_name
  username = var.db_username
  password = var.db_password

  db_subnet_group_name   = aws_db_subnet_group.lab.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false

  skip_final_snapshot = true
  deletion_protection = false

  tags = { Name = "fulfillment" }
}
