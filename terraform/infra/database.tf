resource "aws_db_subnet_group" "database" {
  name       = local.name
  subnet_ids = module.vpc.private_subnets
}

resource "aws_security_group" "database" {
  name        = "${local.name}-database"
  description = "PostgreSQL access for PX-114 EKS nodes."
  vpc_id      = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "postgres_from_nodes" {
  security_group_id            = aws_security_group.database.id
  referenced_security_group_id = module.eks.cluster_primary_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_db_instance" "database" {
  identifier                  = "${local.name}-postgres"
  engine                      = "postgres"
  engine_version              = "17"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  storage_type                = "gp3"
  storage_encrypted           = true
  db_name                     = "projectx"
  username                    = "px114_admin"
  manage_master_user_password = true

  db_subnet_group_name    = aws_db_subnet_group.database.name
  vpc_security_group_ids  = [aws_security_group.database.id]
  publicly_accessible     = false
  backup_retention_period = 1
  skip_final_snapshot     = true
}

output "database_host" {
  value = aws_db_instance.database.address
}

output "database_port" {
  value = aws_db_instance.database.port
}

output "database_name" {
  value = aws_db_instance.database.db_name
}

output "database_master_username" {
  value = aws_db_instance.database.username
}

output "database_master_secret_arn" {
  value = aws_db_instance.database.master_user_secret[0].secret_arn
}
