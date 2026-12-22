# Week 1 AWS Lab — Deploy ResilientFulfillmentService (Console-First)
Study plan: `/Users/anthonyjoyner/Documents/Projects/learning-path/study-plan-amigoscode-winning-engineer.md` §6 Week 1 (Dec 16–22)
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

---

## Appendix B — CLI equivalents (everything we ran, reproducible)
Created with the mentor session 2026-12-21. Region is **us-east-1 (N. Virginia)** throughout — check the console region dropdown before every console step, CLI `--region` everywhere here.

**Lab state (verified 2026-12-21):**
- VPC `nexabank-lab-vpc` = `vpc-0da90946f5ab8c1f0` (10.0.0.0/16) · public subnets 10.0.1.0/24 (1a), 10.0.2.0/24 (1b) · private 10.0.11.0/24 (1a), 10.0.12.0/24 (1b)
- SGs: `app-sg` = `sg-00b15894ec0467527` (8080+22 from owner IP/32 only) · `rds-sg` = `sg-0c58e7844dff2efe7` (5432 from app-sg only)
- DB subnet group: `lab-private` (the 2 private subnets) · RDS: `fulfillment`, `db.t3.micro`, PostgreSQL 18.3, DB `fulfillmentdb`, user **`fulfillmentadm`** (16-char limit!), endpoint `fulfillment.cyz20qmyy8lb.us-east-1.rds.amazonaws.com:5432`, PubliclyAccessible=false

```bash
# ── 0. Login + identity (browser SSO; NEVER paste keys in chat/git) ──
aws login
aws sts get-caller-identity            # expect arn:aws:iam::<acct>:user/anthony
aws configure get region               # expect us-east-1

# ── 1. VPC + subnets + IGW + routes (all FREE) ──
aws ec2 create-vpc --cidr-block 10.0.0.0/16 --region us-east-1 \
  --tag-specifications 'ResourceType=vpc,Tags=[{Key=Name,Value=nexabank-lab-vpc},{Key=bootcamp,Value=week1}]'
aws ec2 modify-vpc-attribute --vpc-id vpc-0da90946f5ab8c1f0 --enable-dns-hostnames
aws ec2 create-subnet --vpc-id vpc-0da90946f5ab8c1f0 --cidr-block 10.0.1.0/24  --availability-zone us-east-1a   # lab-public-1a
aws ec2 create-subnet --vpc-id vpc-0da90946f5ab8c1f0 --cidr-block 10.0.2.0/24  --availability-zone us-east-1b   # lab-public-1b
aws ec2 create-subnet --vpc-id vpc-0da90946f5ab8c1f0 --cidr-block 10.0.11.0/24 --availability-zone us-east-1a   # lab-private-1a
aws ec2 create-subnet --vpc-id vpc-0da90946f5ab8c1f0 --cidr-block 10.0.12.0/24 --availability-zone us-east-1b   # lab-private-1b
IGW=$(aws ec2 create-internet-gateway --query InternetGateway.InternetGatewayId --output text)
aws ec2 attach-internet-gateway --vpc-id vpc-0da90946f5ab8c1f0 --internet-gateway-id $IGW
# public route table: 0.0.0.0/0 -> IGW, associate public subnets · private route table: local only, associate private subnets
aws ec2 create-route-table --vpc-id vpc-0da90946f5ab8c1f0
aws ec2 create-route --route-table-id <public-rt-id> --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW

# ── 2. Security groups (SG-to-SG referencing = least privilege) ──
MYIP=$(curl -s https://checkip.amazonaws.com)
aws ec2 create-security-group --group-name app-sg --description "Week1 lab app" --vpc-id vpc-0da90946f5ab8c1f0
aws ec2 authorize-security-group-ingress --group-id sg-00b15894ec0467527 --protocol tcp --port 8080 --cidr $MYIP/32
aws ec2 authorize-security-group-ingress --group-id sg-00b15894ec0467527 --protocol tcp --port 22   --cidr $MYIP/32
aws ec2 create-security-group --group-name rds-sg --description "Week1 lab RDS" --vpc-id vpc-0da90946f5ab8c1f0
aws ec2 authorize-security-group-ingress --group-id sg-0c58e7844dff2efe7 --protocol tcp --port 5432 --source-group sg-00b15894ec0467527

# ── 3. DB subnet group ──
aws rds create-db-subnet-group --db-subnet-group-name lab-private --db-subnet-group-description "Week 1 lab private subnets" \
  --vpc-id vpc-0da90946f5ab8c1f0 --subnet-ids subnet-0e523355cd0cb665d subnet-012c0e3fa14c7f447

# ── 4. RDS instance (password prompted, never echoed/committed) ──
read -s DB_MASTER_PASSWORD   # type password at prompt
aws rds create-db-instance --db-instance-identifier fulfillment \
  --db-instance-class db.t3.micro --engine postgres --engine-version 18.3 \
  --master-username fulfillmentadm --master-user-password "$DB_MASTER_PASSWORD" \
  --allocated-storage 20 --storage-type gp2 --db-name fulfillmentdb \
  --vpc-security-group-ids sg-0c58e7844dff2efe7 --db-subnet-group-name lab-private \
  --publicly-accessible false --backup-retention-period 1 --port 5432 \
  --tags Key=bootcamp,Value=week1
unset DB_MASTER_PASSWORD
# NOTE: console Sandbox template chose db.t3.micro/gp2 (both Free-Tier eligible). If you
# recreate manually, db.t4g.micro also works. PG 18 chosen over 15: PG15 standard support
# ended Nov 2025 (paid Extended Support); keep "Enable RDS Extended Support" UNCHECKED.
# Credential mode: Self managed. "Managed in Secrets Manager" adds Secrets Manager charges.

# ── 5. Poll + verify ──
aws rds describe-db-instances --db-instance-identifier fulfillment --query 'DBInstances[0].DBInstanceStatus' --output text
aws rds describe-db-instances --db-instance-identifier fulfillment \
  --query 'DBInstances[0].{Endpoint:Endpoint.Address,Port:Endpoint.Port,DBName:DBName,User:MasterUsername,Public:PubliclyAccessible}' --output json
aws rds describe-db-subnet-groups --db-subnet-group-name lab-private
aws ec2 describe-security-groups --group-ids sg-0c58e7844dff2efe7

# ── 6. Cost checks ──
# Console: Billing -> Free Tier dashboard (authoritative). CLI (needs Cost Explorer enabled):
aws ce get-cost-and-usage --time-period Start=$(date -v-1m +%Y-%m-01),End=$(date +%Y-%m-%d) \
  --granularity MONTHLY --metrics BlendedCost UnblendedCost --group-by Type=DIMENSION,Key=SERVICE

# ── 7. Nightly pause (RDS stop auto-restarts after 7 days max!) ──
aws rds stop-db-instance --db-instance-identifier fulfillment
aws rds start-db-instance --db-instance-identifier fulfillment   # resume next session

# ── 8. Teardown (order matters; EC2 first when it exists) ──
aws ec2 terminate-instances --instance-ids <ec2-id>                # when EC2 exists
aws rds delete-db-instance --db-instance-identifier fulfillment --skip-final-snapshot --delete-automated-backups
aws rds wait db-instance-deleted --db-instance-identifier fulfillment
aws rds delete-db-subnet-group --db-subnet-group-name lab-private
aws ec2 revoke-security-group-ingress --group-id sg-0c58e7844dff2efe7 --protocol tcp --port 5432 --source-group sg-00b15894ec0467527
aws ec2 delete-security-group --group-id sg-0c58e7844dff2efe7
aws ec2 delete-security-group --group-id sg-00b15894ec0467527
# then: disassociate+delete IGW, delete route tables, subnets, finally the VPC
aws ec2 delete-vpc --vpc-id vpc-0da90946f5ab8c1f0   # only works once everything inside is gone
```
Lesson from today: console region ≠ CLI region, master username ≤16 chars, and “Managed in Secrets Manager” / Extended Support / NAT / ALB are the silent paid traps — the expensive defaults are opt-ins you must actively uncheck.

## Appendix C — EC2 + ECR + SSM commands (2026-12-21, verified live)
Lab state: EC2 `i-0c151437909ac45e2` t4g.micro (arm64) in `lab-public-1a`, IAM profile `nexabank-lab-ec2`, ECR repo `resilient-fulfillment:week1` (digest `sha256:94cdf50642d0…`), app+redis via `/opt/fulfillment-lab/docker-compose.aws.yml` on the instance.

```bash
# ── Prep (Mac) ──
aws ecr create-repository --repository-name resilient-fulfillment --image-tag-mutability MUTABLE --image-scanning-configuration scanOnPush=true
aws iam create-role --role-name nexabank-lab-ec2 --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
aws iam attach-role-policy --role-name nexabank-lab-ec2 --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam attach-role-policy --role-name nexabank-lab-ec2 --policy-arn arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly
aws iam create-instance-profile --instance-profile-name nexabank-lab-ec2
aws iam add-role-to-instance-profile --instance-profile-name nexabank-lab-ec2 --role-name nexabank-lab-ec2

# ── Push image (Mac Docker -> ECR; arm64 image matches t4g Graviton) ──
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin 099576493002.dkr.ecr.us-east-1.amazonaws.com
docker tag resilient-fulfillment:week1 099576493002.dkr.ecr.us-east-1.amazonaws.com/resilient-fulfillment:week1
docker push 099576493002.dkr.ecr.us-east-1.amazonaws.com/resilient-fulfillment:week1

# ── Instance lifecycle ──
aws ec2 start-instances --instance-ids i-0c151437909ac45e2
aws ec2 wait instance-running --instance-ids i-0c151437909ac45e2
aws ec2 describe-instance-status --instance-ids i-0c151437909ac45e2   # wait Instance+System = ok
aws ec2 stop-instances --instance-ids i-0c151437909ac45e2            # lunch/nightly pause ($0 compute; new public IP on restart)
aws ec2 wait instance-stopped --instance-ids i-0c151437909ac45e2

# ── SSM remote execution (no SSH keys; auth via instance profile) ──
aws ssm describe-instance-information --filters "Key=InstanceIds,Values=i-0c151437909ac45e2"   # PingStatus Online
aws ssm send-command --instance-ids i-0c151437909ac45e2 --document-name AWS-RunShellScript --parameters file://ssm-params.json
aws ssm get-command-invocation --command-id <id> --instance-id i-0c151437909ac45e2
# On console: EC2 -> Connect -> Session Manager tab (browser terminal, ssm-user; sudo -i for root)

# ── Docker Compose on AL2023 (gotcha: dnf has no docker-compose-plugin) ──
curl -SL https://github.com/docker/compose/releases/download/v2.29.7/docker-compose-linux-aarch64 -o /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose
mkdir -p /root/.docker/cli-plugins && ln -sf /usr/local/bin/docker-compose /root/.docker/cli-plugins/docker-compose
docker compose version

# ── Deploy ──
cd /opt/fulfillment-lab
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin 099576493002.dkr.ecr.us-east-1.amazonaws.com
docker compose --env-file .env.aws -f docker-compose.aws.yml pull
docker compose --env-file .env.aws -f docker-compose.aws.yml up -d
curl -s http://localhost:8080/actuator/health        # expect db: PostgreSQL UP (RDS), redis UP
```

**Two hard-won lessons (2026-12-21):**
1. **Compose env interpolation mangles special-char passwords.** Symptom: `FATAL: password authentication failed` while `psql` with the exact file value succeeded; file vs container `sha256` differed at equal length. Fix: single-quote the value in `.env.aws` (`DB_PASSWORD='…'`) and enter it with `getpass` (never `sed`, which expands `&`/`/`). Verify by comparing hashes, never printing the secret.
2. **AL2023 `dnf install docker` does not include the Compose plugin** and `docker-compose-plugin` is not in the default repos — install the standalone aarch64 binary + cli-plugins symlink above. User-data runs only on first boot; a stopped/started instance keeps `/opt/fulfillment-lab` and pulled images.

## Appendix D — Session checkpoint 2026-12-21 (STOPPED, $0)
Live-verified this session, then stopped cleanly:
- App dashboard, Prometheus (`/api/v1/targets` = up, `resilience4j_circuitbreaker_state` flowing) and Grafana (dashboard provisioned) reachable at the EC2 public IP (ports 8080/9090/3000, `app-sg` = owner IP only). Test orders persisted to RDS (`ORD-4F75CDD7`, `ORD-3705B3D3`).
- EC2 `i-0c151437909ac45e2` (t4g.micro, `lab-public-1a`, profile `nexabank-lab-ec2`): **stopped** (EBS retained; new public IP on start).
- RDS `fulfillment` (db.t3.micro, PG 18.3, `fulfillmentdb`, user `fulfillmentadm`): **stopped**. ⚠️ RDS stop auto-restarts after 7 days — start it intentionally or delete before then if the lab is done.
- Password lesson: Compose interpolates env_file values — a `$`/`&` password gets mangled (same length, different hash). Single-quote `DB_PASSWORD='…'` in `.env.aws` + enter via Python `getpass` (never `sed`). A temporary lab password was rotated in this session — **rotate to AWS Secrets Manager before any non-lab use; never commit passwords**.
- Prometheus gotcha: pin `--config.file=/etc/prometheus/prometheus.yml` (latest image defaults to a relative path under its workdir and crash-loops otherwise).
- Prometheus crash-loop root cause: latest `prom/prometheus` image defaults to looking for its config file at a relative path under its workdir; we mount it at `/etc/prometheus/prometheus.yml`. Fixed by pinning `--config.file=/etc/prometheus/prometheus.yml` in both compose files (committed). Prometheus scrape config (`job: resilient-fulfillment`, target `fulfillment-service:8080`, `/actuator/prometheus`) now yields `resilience4j_circuitbreaker_state` etc. Grafana (port 3000, admin/admin) has the provisioned `Resilient Fulfillment — Spring Boot / Resilience4j` dashboard; Prometheus UI on port 9090.

**Resume next session (in order):**
```bash
aws login   # CLI sessions expire — re-auth first
aws rds start-db-instance --db-instance-identifier fulfillment
aws ec2 start-instances --instance-ids i-0c151437909ac45e2
aws rds wait db-instance-available --db-instance-identifier fulfillment
aws ec2 wait instance-running --instance-ids i-0c151437909ac45e2
aws ec2 describe-instances --instance-ids i-0c151437909ac45e2 --query 'Reservations[0].Instances[0].PublicIpAddress' --output text
# containers have restart:unless-stopped — give the app ~60s, then:
curl -s http://<new-ec2-ip>:8080/actuator/health     # expect UP (PostgreSQL + redis)
# Grafana: http://<new-ec2-ip>:3000  (admin/admin — change it) · Prometheus: http://<new-ec2-ip>:9090
```
If containers don't come back on their own: SSM → `cd /opt/fulfillment-lab && docker compose --env-file .env.aws -f docker-compose.aws.yml up -d` (the on-instance compose copy predates the redis `restart:` fix — re-copy `aws/docker-compose.aws.yml` from git first). The on-instance copy is current as of 2026-12-22 (includes redis `restart:unless-stopped` and the prometheus `--config.file` pin).
