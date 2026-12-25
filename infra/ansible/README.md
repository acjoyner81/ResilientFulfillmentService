# Ansible for the AWS lab

Configures the EC2 host (Docker + the compose stack). Terraform creates the
infrastructure; Ansible configures it - the usual split.

## Install (local, no cost)

```bash
brew install ansible
ansible --version
```

## Local practice (no AWS needed)

```bash
cd infra/ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook --syntax-check site.yml
ansible-lint site.yml
ansible-inventory --graph
```

`--check` (dry run) against a real host needs the SSM connection below; tasks
that install packages cannot be fully predicted in check mode.

## Running it against the lab

Prerequisites: AWS credentials (`aws login`), `amazon.aws` collection,
`session-manager-plugin` (`brew install --cask session-manager-plugin`), and the
EC2 instance running with the `nexabank-lab-ec2` profile.

```bash
# secrets: RDS endpoint + password in an encrypted file
ansible-vault create secrets.yml      # db_url: jdbc:postgresql://.../fulfillmentdb  db_password: ...

ansible-playbook site.yml --ask-vault-pass
```

The inventory connects through SSM (`ansible_connection: aws_ssm`), so no SSH
keys and no port 22 are involved. Variables live in
`roles/app/defaults/main.yml`; override with `-e` or the vault file.

## What it does

| Role | Tasks |
|---|---|
| `docker` | install Docker (AL2023 dnf), enable it, install the standalone Compose plugin |
| `app` | copy the compose + monitoring files, render `.env`, log in to ECR, `docker compose up` via `community.docker.docker_compose_v2` |

## Idempotence

Every task is idempotent: `dnf`, `service`, `get_url`, `copy`, `template` and the
compose module only change what is out of date. A second run should report
`changed=0`. That is the Ansible test: run it twice.
