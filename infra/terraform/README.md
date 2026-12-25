# Terraform for the AWS lab

Manages the Week-1 AWS lab (VPC, security groups, RDS PostgreSQL, EC2, ECR) as
code. The resources already exist, so the workflow is **import, reconcile to
zero drift, then destroy/redeploy drills**. Never `apply` blindly against the
live lab before the plan is clean.

## Install (local, no cost)

```bash
brew tap hashicorp/tap
brew install hashicorp/tap/terraform   # not in homebrew-core
terraform version
```

## Phase 0 - offline checks (no AWS credentials needed)

```bash
terraform init -backend=false   # downloads the AWS provider
terraform fmt -check -recursive
terraform validate
```

## Phase 1 - discover the real values (AWS session must be live)

```bash
aws login   # or your usual credential setup

VPC=vpc-0da90946f5ab8c1f0
aws ec2 describe-vpcs --vpc-ids $VPC --query 'Vpcs[0].CidrBlock'
aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC \
  --query 'Subnets[].[SubnetId,CidrBlock,AvailabilityZone,MapPublicIpOnLaunch,Tags[?Key==`Name`].Value|[0]]' --output table
aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values=$VPC --query 'InternetGateways[].InternetGatewayId'
aws ec2 describe-route-tables --filters Name=vpc-id,Values=$VPC \
  --query 'RouteTables[].[RouteTableId,Tags[?Key==`Name`].Value|[0],Routes[].GatewayId]' --output table
aws ec2 describe-instances --instance-ids i-0c151437909ac45e2 \
  --query 'Reservations[].Instances[].SubnetId'
```

Paste the values into `terraform.tfvars` (copy the example) and the missing
`import` blocks into `imports.tf`.

## Phase 2 - import and reconcile

```bash
export TF_VAR_db_password="$(read -s -p 'RDS password: ' p && echo "$p")"   # never write it to a file

terraform plan -out=tfplan    # shows the imports + the drift to fix
terraform apply tfplan       # adopts the resources (imports only, no replacement if the config matches)

terraform plan               # goal: "No changes"
```

If the plan wants to **replace** a resource, the config does not match reality:
fix the config (usually a CIDR, AZ, instance class, username or version) and
plan again. Do not apply a replacement plan against the live lab.

## Phase 3 - drills (only when you deliberately want to rebuild)

```bash
terraform destroy            # deletes the lab (cost guard)
terraform apply              # rebuilds it from code - the "zero-console redeploy"
```

Cost: nothing while the EC2 instance and RDS instance are stopped/destroyed;
`terraform plan` is free (API calls only).

## State

Local state (`terraform.tfstate`) is gitignored. Later, uncomment the S3
backend in `versions.tf` so state is remote and lockable.
