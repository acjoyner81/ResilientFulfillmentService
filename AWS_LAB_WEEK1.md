# Week 1 AWS Lab — Deploy ResilientFulfillmentService (Console-First)
Study plan: `~/Documents/Projects/study-plan-amigoscode-winning-engineer.md` §6 Week 1 (Dec 16–22)
Video anchor: Amigoscode 11:17 AWS & Cloud → 14:11 (your link) → 14:51 DevOps

**Goal:** one running instance at `http://<EC2-public-IP>:8080/` (your dashboard), RDS in a private
subnet, and you able to explain every box below unaided. Console first, Terraform in Week 2 rebuilds this exact stack.

## Target architecture (what you will build by clicking)

```
Internet ──► EC2 t4g.micro ARM Free-Tier (PUBLIC subnet 10.0.1.0/24, AZ us-east-1a)
                 │  SG "app-sg": 8080 from My-IP only · 22 via SSM (no SSH)
                 ├── Docker: fulfillment-app:8080 ──► redis:6379 (container network, NOT exposed)
                 └── IAM role: AmazonSSMManagedInstanceCore (+ ECR read)
                          │
                          ▼  SG "rds-sg": 5432 from app-sg ONLY
             RDS PostgreSQL 15 (PRIVATE subnets 10.0.11.0/24 + 10.0.12.0/24, AZs 1a/1b, db.t3.micro)
ECR repo: resilient-fulfillment:week1   (image pushed from your Mac)
```

WHY t4g.micro (cost-first, user requirement 2026-12-16): t4g.micro is Free-Tier eligible
(750 hrs/mo, 12 months) AND ARM — matches your Mac's arm64 Docker image natively, no cross-build.
t3.small would be ≈$15/mo and t3.micro is x86 (needs --platform linux/amd64 rebuild). Trade-off:
1GB RAM — the user-data below adds a 2GB swap file so app (-Xmx512m) + Redis survive; the
latency-spike scenario may be slower, acceptable for Week 1. If the account is >12 months old
(no free tier), STOP before launching anything and tell your coach — do not proceed into paid usage.

## Step 0 — Account & login (BLOCKER today: NoCredentials)
1. AWS account exists? If not: aws.amazon.com → create account (Free Tier). Root MFA on.
2. On your Mac: `aws login` (browser SSO flow, CLI v2.34 supports it) — **never paste access keys in chat.**
3. Verify yourself: `aws sts get-caller-identity` and confirm region `us-east-1` (already your default).
4. Start Docker Desktop locally (daemon was NOT running when checked) → later `docker build -t resilient-fulfillment:week1 .`

## Step 1 — VPC (VPC console → Create VPC → VPC and more options)
| Setting | Value | Why (say it out loud) |
|---|---|---|
|Name|nexabank-lab-vpc|—|
|IPv4 CIDR|10.0.0.0/16|65,536 addresses, private RFC1918 space|
|AZs|2|RDS DB subnet group needs ≥2 AZs|
|Public subnets|2 (1a, 1b)|EC2 needs a public subnet (IGW route) to pull ECR image|
|Private subnets|2 (1a, 1b)|RDS lives here — "private" = no IGW route, not reachable from internet|
|NAT gateway|**None** (lab cost save)|Private subnet has no outbound — fine, EC2 is in public subnet|
|Default VPC tags|`bootcamp=week1` (optional)|Tag everything: teardown + cost hunting|

→ This creates VPC, subnets, route tables, IGW automatically. **Interview check:** public vs private =
route table entry `0.0.0.0/0 → igw-xxx`, nothing to do with IP type.

## Step 2 — RDS PostgreSQL (RDS console → Create database)
- Engine: PostgreSQL 15 · Template: **Free tier** · DB instance: db.t3.micro · Storage 20GB gp3 (no autoscaling)
- DB identifier / master user: `fulfillment` / `fulfillment_admin` · Password: strong, save it (goes in `.env.aws` on EC2)
- Connectivity: **Public access = No** · VPC = nexabank-lab-vpc · Subnet group = default (created in Step 1)
- **Security group: create new** `rds-sg` — add rule: type PostgreSQL, source = **custom → select `app-sg`** (Step 3;
  if you do RDS first, temporarily note its SG and edit the rule after Step 3). Never `0.0.0.0/0`.
- Initial database name: `fulfillmentdb`
- Backup retention: 1 day (lab) · Deletion protection: **off** (lab) · Estimated monthly ≈ $0 on free tier (750h db.t3.micro + 20GB)
- Wait until **Available** (~5–10 min). Copy the **Endpoint** — that's `DB_URL`'s host.

## Step 3 — Security groups (EC2 console → Security Groups)
`app-sg` (attach to EC2 in Step 4):
| Direction | Type | Source | Why |
|---|---|---|---|
|Inbound|Custom TCP 8080|My IP (auto-detected)|Dashboard only from your house IP|
|Inbound|—|NO 22 rule|You will use SSM Session Manager, not SSH keys|
|Outbound|All|0.0.0.0/0|Pull ECR image + OS updates|
`rds-sg`: inbound PostgreSQL 5432 ← `app-sg` (group-to-group referencing = least privilege).

## Step 4 — IAM role + EC2 instance
IAM → Roles → Create: EC2 → `AmazonSSMManagedInstanceCore` + `AmazonEC2ContainerRegistryReadOnly`; name `nexabank-lab-ec2`.
EC2 → Launch instances:
- Name `fulfillment-app` · AMI **Amazon Linux 2023** · Instance type **t4g.micro** (ARM, Free Tier) · Key pair: **None** (SSM)
- Network: VPC nexabank-lab-vpc · Subnet: **public 1a** · Auto-assign public IP: Enable · SG: app-sg · IAM role: above
- Storage: 16GB gp3 (default 8 too small for Docker images) · Tags: `bootcamp=week1`
- Advanced → User data (installs Docker at boot — paste exactly):
```bash
#!/bin/bash
dnf install -y docker
systemctl enable --now docker
usermod -aG docker ec2-user
# 1GB-RAM safety net for the free-tier box: 2GB swap file
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
```
- Launch → wait → EC2 → Connect → **Session Manager** tab → Connect (browser terminal, no key). In it:
  `docker --version` (may need logout/login or `newgrp docker`).

## Step 5 — ECR repo (Console → ECR → Create repository)
Name `resilient-fulfillment`, image tag immutability off (lab), lifecycle: expire untagged after 1 day (optional).
Then on your Mac:
```bash
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin <account-id>.dkr.ecr.us-east-1.amazonaws.com
docker build -t resilient-fulfillment:week1 .
docker tag resilient-fulfillment:week1 <account-id>.dkr.ecr.us-east-1.amazonaws.com/resilient-fulfillment:week1
docker push <account-id>.dkr.ecr.us-east-1.amazonaws.com/resilient-fulfillment:week1
```

## Step 6 — Run it (in SSM terminal on EC2)
```bash
mkdir -p ~/app && cd ~/app
# Console: S3 not needed — copy compose + env via SSM? Simplest: edit inline.
# Create .env.aws from aws/.env.aws.example with YOUR RDS endpoint + password, chmod 600.
# Create docker-compose.aws.yml (copy content from repo aws/ folder, paste via SSM file manager or heredoc).
docker login ... (same ECR login, or attach ECR read — role already has it; `aws ecr get-login-password` works on-instance)
docker compose --env-file .env.aws -f docker-compose.aws.yml pull
docker compose --env-file .env.aws -f docker-compose.aws.yml up -d
docker logs fulfillment-app        # wait for "Started ...Application"
curl -s localhost:8080/actuator/health
```
Verify from your Mac browser: `http://<EC2-public-IP>:8080/` dashboard →
Scenario A (normal order) → expect `COMPLETED`; check RDS in console (RDS → Connectivity shows endpoint; app logs show Postgres dialect).
Actuator: `http://<IP>:8080/actuator/prometheus` and `/actuator/circuitbreakers`.

## Step 7 — Diagram + explain (the actual study deliverable)
Draw the architecture box-by-box and record yourself explaining: VPC/subnets/routes, why RDS is private,
why SG-to-SG (not IPs), SSM vs SSH, ECR pull path, 12-factor env config. Anything you can't say = Week-2 research list.

## Cost guardrails & teardown (do this every night — lab discipline = interview story)
- **$0 plan (verify in Billing → Free Tier dashboard before/after each step):** t4g.micro 750h/mo free, RDS db.t3.micro 750h/mo free, 20GB storage free, ECR 500MB private free. Deliberately EXCLUDED as paid traps: NAT Gateway (~$32/mo), ALB (~$16/mo), ElastiCache, t3.small, multi-AZ RDS,gp3 beyond 20GB. If your account is past 12-month free tier, these become ~$12-15/mo — stop and reassess first. **Daily check: Billing → Cost Explorer.**
- Optional: Billing → Budgets → create $5/mo alarm email.
- Nightly: EC2 → Instance state → **Stop** (compute $0; EBS ~$1/mo stays). RDS: stop ≤7 days (auto-restarts) or snapshot+delete.
- Final teardown order: delete EC2 → RDS (uncheck deletion protection, no final snapshot) → ECR images → VPC (Console: delete VPC deletes subnets/routes/IGW/SGs).

## Week 2 preview — console click → Terraform resource
VPC/subnets/routes/IGW → `aws_vpc/aws_subnet/aws_route_table/aws_internet_gateway` ·
app-sg/rds-sg → `aws_security_group` · RDS → `aws_db_instance`+`aws_db_subnet_group` · EC2 → `aws_instance`+user_data ·
IAM → `aws_iam_role/role_policy_attachment` · ECR → `aws_ecr_repository`. Same stack, zero console clicks.
