# Values for the existing lab are discoverable with the AWS CLI (see README).
# Anything marked "required" has no safe default: fill it in terraform.tfvars.

variable "aws_region" {
  description = "AWS region of the lab."
  type        = string
  default     = "us-east-1"
}

variable "owner_ip_cidr" {
  description = "Your public IP as a /32 CIDR (curl https://checkip.amazonaws.com). Required."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR. Discover: aws ec2 describe-vpcs --vpc-ids vpc-0da90946f5ab8c1f0"
  type        = string
}

variable "availability_zones" {
  description = "AZs used by the subnets (two is enough for RDS)."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs (EC2 lives here)."
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs (RDS lives here)."
  type        = list(string)
}

variable "ec2_subnet_id" {
  description = "Subnet the EC2 instance runs in. Discover: aws ec2 describe-instances --instance-ids i-0c151437909ac45e2 --query 'Reservations[].Instances[].SubnetId'"
  type        = string
}

variable "instance_profile_name" {
  description = "Instance profile granting SSM + ECR read (created outside this stack)."
  type        = string
  default     = "nexabank-lab-ec2"
}

variable "db_engine_version" {
  description = "PostgreSQL engine version of the RDS instance."
  type        = string
  default     = "18.3"
}

variable "db_name" {
  description = "Initial database name."
  type        = string
  default     = "fulfillmentdb"
}

variable "db_username" {
  description = "RDS master username (must stay identical to the existing instance)."
  type        = string
  default     = "fulfillmentadm"
}

variable "db_password" {
  description = "RDS master password. Pass via terraform.tfvars (gitignored) or TF_VAR_db_password. Never commit it."
  type        = string
  sensitive   = true
}

variable "db_subnet_group_name" {
  description = "Existing DB subnet group name."
  type        = string
  default     = "lab-private"
}
