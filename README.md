# FinPulze Global Payments

Secure CI/CD, infrastructure automation, and disaster recovery for a small multi-currency wallet. The API and Postgres run on one EC2 instance. Nginx is the only public entrance. Backups go to a private S3 bucket with the instance role. GitHub Actions scans the image and deploys over SSH.

Bernard (GitHub `DeucesDevops`) adds credentials and follows the runbook below. No real secrets belong in this repository.

## Dependency fix

`app/main.py` imports `dotenv` before it does anything else. `requirements.txt` did not name `python-dotenv`.

What was verified: a bare `import dotenv` fails with `ModuleNotFoundError` until packages are installed. `pip install -r requirements.txt` as it stood did install `python-dotenv` 1.2.4, but only because `uvicorn[standard]` depends on `python-dotenv>=0.13`. After that install the process got past the import and exited on the app's own check for `DATABASE_URL` and `PAYMENT_GATEWAY_SECRET`.

The fix is to declare the import directly, so startup does not depend on the uvicorn extra:

```text
python-dotenv>=1.0.0
```

`sqlalchemy` and `psycopg[binary]` were added in the same file because the wallet now stores its rows in Postgres. Those two were not installed by the original requirements.

## Architecture

```mermaid
flowchart LR
  browser[Browser] -->|443 or 80| nginx[Nginx on EC2]
  nginx -->|127.0.0.1:8000| api[FastAPI container]
  api -->|Compose network| db[Postgres container]
  cron[cron every 12h] --> backup[backup.sh]
  backup -->|docker exec pg_dump| db
  backup -->|instance role| s3[Private S3 bucket]
  gha[GitHub Actions] -->|OIDC opens port 22 for this run| ec2[EC2]
  alarm[CloudWatch CPU greater than 80] --> ec2
```

Port 8000 and port 5432 are bound to `127.0.0.1` on the host. The security group allows 22 only from `my_ip` (plus a temporary runner address during deploy), and 80 and 443 from the internet. It does not allow 8000.

## How each deliverable is met

**D1. App and Postgres wallet.** `app/main.py` is the FastAPI wallet. Users and transactions are SQLAlchemy rows in Postgres. On startup the app creates the tables and inserts `seed@finpulze.local` plus one ledger row when they are missing, so `pg_dump` has real data. `/health` runs `SELECT 1`.

**D2. Containers on loopback.** The root `Dockerfile` builds the API. `docker-compose.yml` runs services `api` and `postgres`. Both published ports are `127.0.0.1` only.

**D3. Python dependencies.** `requirements.txt` lists `python-dotenv`, `sqlalchemy`, and `psycopg[binary]`, plus the original FastAPI stack.

**D4. Env names only.** `.env.example` lists `DATABASE_URL`, `PAYMENT_GATEWAY_SECRET`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `S3_BUCKET`, and `AWS_DEFAULT_REGION` with empty values.

**D5. Ignore rules.** `.gitignore` covers `.env`, `*.tfstate*`, `.terraform/`, `*.pem`, `*.key`, and `id_*`. `terraform.tfvars` is ignored as well. `.env.example` is not ignored.

**D6. Terraform.** `infra/` builds a Ubuntu 24.04 (Canonical) `t3.micro`, a key pair from `ssh_public_key`, the security group described above, an Elastic IP, an instance role that can list the backup bucket and put/get its objects, a private versioned SSE-S3 bucket with public access blocked, and a CloudWatch CPU alarm above 80 percent with dimension `InstanceId`. `user_data.sh` installs Docker Engine, the Compose plugin, Nginx, Certbot's Nginx plugin, and the AWS CLI.

**D7. Nginx and Certbot.** `nginx/finpulze.conf` proxies to `http://127.0.0.1:8000`. `server_name` is `${DUCKDNS_DOMAIN}`. The file ends with a marked `certbot --nginx` placeholder.

**D8. Backups.** `scripts/backup.sh` runs `docker exec` `pg_dump`, uploads `postgres/backup_<UTC timestamp>.sql` with the instance role, and deletes the local file. The header has the 12-hour cron line and a restore test into a scratch database.

**D9. GitHub Actions.** `.github/workflows/deploy.yml` checks out the repo, assumes an IAM role with OIDC, builds the image, and runs Trivy with `exit-code: 1` and `severity: CRITICAL`. It adds the runner's public IP to port 22, copies the release files with SCP (not `.env`), runs `docker compose up -d --build`, and removes the runner IP in an `always()` step. Actions are pinned to full commit SHAs. Workflow permissions are `id-token: write` and `contents: read`.

**D10. Evidence.** `docs/evidence/README.md` lists the screenshot to take for D1–D10.

## Layout

| Path | Role |
| --- | --- |
| `app/main.py` | Wallet API, dashboard, Postgres models, and the seed row |
| `Dockerfile` | API image (Python 3.11, non-root user, uvicorn on port 8000 inside the container) |
| `docker-compose.yml` | `api` and `postgres`, loopback port bindings |
| `requirements.txt` | Direct Python dependencies, including python-dotenv and the Postgres driver |
| `.env.example` | Variable names only |
| `.env` | Real values, on the server or your laptop, never committed |
| `.gitignore` | Env files, Terraform state, private keys |
| `.dockerignore` | Keeps `.env`, state, and keys out of the image build |
| `infra/providers.tf` | AWS provider, region `us-east-1` |
| `infra/variables.tf` | `my_ip`, `ssh_public_key`, bucket name, key name, instance type |
| `infra/main.tf` | Network, EC2, EIP, security group, IAM, S3, CloudWatch alarm |
| `infra/outputs.tf` | Public IP, bucket, instance id, security group id, and related ids |
| `infra/user_data.sh` | First-boot install of Docker, Nginx, Certbot, AWS CLI |
| `infra/terraform.tfvars.example` | Placeholder tfvars. Copy to `terraform.tfvars` and edit |
| `nginx/finpulze.conf` | Reverse proxy template and Certbot placeholder |
| `scripts/backup.sh` | `pg_dump`, S3 upload, local delete, cron line, restore test |
| `.github/workflows/deploy.yml` | Trivy gate and SSH deploy |
| `docs/evidence/README.md` | Screenshot list for D1–D10 |

## Runbook

Run these in order from your own machine and AWS account. Commands that say "on the server" run after SSH. Placeholders in `ALL_CAPS` are yours to replace. Do not commit the files you fill in.

### 1. AWS CLI credentials for Terraform

These keys are for your laptop only. The EC2 instance does not get them. It uses its IAM role to reach S3.

```bash
aws configure
aws sts get-caller-identity
```

### 2. SSH key

```bash
ssh-keygen -t ed25519 -f ~/.ssh/finpulze -C finpulze
```

Leave the private key in `~/.ssh/finpulze`. You will paste that private key into a GitHub secret later. Paste only the public key into Terraform.

```bash
cat ~/.ssh/finpulze.pub
curl -fsSL https://checkip.amazonaws.com
```

The second command prints the address Terraform should allow for SSH. Write it as a `/32` CIDR, for example `203.0.113.10/32`.

### 3. Terraform variables

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
my_ip              = "YOUR_IP/32"
ssh_public_key     = "ssh-ed25519 YOUR_PUBLIC_KEY finpulze"
backup_bucket_name = "finpulze-backups-YOUR-UNIQUE-SUFFIX"
key_name           = "finpulze-key"
instance_type      = "t3.micro"
```

`backup_bucket_name` must be globally unique and lowercase. `terraform.tfvars` is gitignored.

### 4. Provision

```bash
terraform init
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

Write down `public_ip`, `backup_bucket_name`, `instance_id`, and `security_group_id`. Keep `terraform.tfstate` on this machine. It is gitignored and it identifies your resources.

### 5. DuckDNS

1. Sign in at [https://www.duckdns.org/](https://www.duckdns.org/).
2. Create a subdomain, for example `finpulze`. The hostname is `finpulze.duckdns.org`.
3. Set the current IP to the `public_ip` output from Terraform.
4. Leave the DuckDNS token on DuckDNS. Do not put it in git or in `.env`.

### 6. Wait for first boot, then write `.env` on the server

```bash
ssh -i ~/.ssh/finpulze ubuntu@ELASTIC_IP
cloud-init status --wait
```

`user_data.sh` creates `/opt/finpulze` owned by `ubuntu` and adds that user to the `docker` group. Log out and back in once so the group applies:

```bash
exit
ssh -i ~/.ssh/finpulze ubuntu@ELASTIC_IP
```

Create the env file on the server. The database host inside Compose is the service name `postgres`, not `127.0.0.1`.

```bash
install -m 600 /dev/null /opt/finpulze/.env
nano /opt/finpulze/.env
```

```text
DATABASE_URL=postgresql+psycopg://POSTGRES_USER:POSTGRES_PASSWORD@postgres:5432/POSTGRES_DB
PAYMENT_GATEWAY_SECRET=OUTPUT_OF_openssl_rand_hex_32
POSTGRES_USER=finpulze
POSTGRES_PASSWORD=CHOOSE_A_DATABASE_PASSWORD
POSTGRES_DB=finpulze
S3_BUCKET=BACKUP_BUCKET_NAME_FROM_TERRAFORM
AWS_DEFAULT_REGION=us-east-1
```

Generate the gateway secret on the server and paste it as the value. Do not commit it.

```bash
openssl rand -hex 32
```

If the database password contains `@`, `:`, `/`, or `#`, percent-encode it inside `DATABASE_URL` only.

### 7. Put the code on the server the first time

From your laptop, in the repository root (this does not copy `.env`):

```bash
rsync -av --exclude .git --exclude .env --exclude infra/.terraform --exclude 'infra/*.tfstate*' \
  ./ ubuntu@ELASTIC_IP:/opt/finpulze/
```

On the server:

```bash
cd /opt/finpulze
docker compose up -d --build
docker compose ps
curl -fsS http://127.0.0.1:8000/health
curl -fsS 'http://127.0.0.1:8000/api/v1/wallet?email=seed@finpulze.local'
```

`/health` should report `"database": "ok"`. The wallet call should show `seed@finpulze.local` with balance `100.0`. Later pushes to `main` run the same `docker compose up -d --build` and do not replace `.env`.

### 8. Nginx and Certbot

On the server, after DuckDNS answers for this Elastic IP:

```bash
export DUCKDNS_DOMAIN=your-name.duckdns.org
sudo envsubst '${DUCKDNS_DOMAIN}' \
  < /opt/finpulze/nginx/finpulze.conf \
  | sudo tee /etc/nginx/sites-available/finpulze.conf >/dev/null
sudo ln -sf /etc/nginx/sites-available/finpulze.conf /etc/nginx/sites-enabled/finpulze.conf
sudo rm -f /etc/nginx/sites-enabled/default
sudo nginx -t && sudo systemctl reload nginx
curl -fsS -H "Host: ${DUCKDNS_DOMAIN}" http://127.0.0.1/health
```

The Certbot step marked in `nginx/finpulze.conf`:

```bash
sudo certbot --nginx -d "${DUCKDNS_DOMAIN}" --agree-tos --non-interactive -m YOUR_EMAIL
```

Then open `https://your-name.duckdns.org/` in a browser.

### 9. GitHub OIDC role and security group

In the IAM console, add an identity provider if you do not already have one:

- Type: OpenID Connect
- Provider URL: `https://token.actions.githubusercontent.com`
- Audience: `sts.amazonaws.com`

Create a role named `finpulze-github-actions` that trusts that provider. Trust policy (replace `ACCOUNT_ID`):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::ACCOUNT_ID:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:DeucesDevops/finpulze-payment:ref:refs/heads/main"
        }
      }
    }
  ]
}
```

Permissions policy (replace `ACCOUNT_ID` and `SECURITY_GROUP_ID`). This is the only AWS access the workflow needs: it opens and closes TCP 22 for the runner.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "TemporarySshForActions",
      "Effect": "Allow",
      "Action": [
        "ec2:AuthorizeSecurityGroupIngress",
        "ec2:RevokeSecurityGroupIngress"
      ],
      "Resource": "arn:aws:ec2:us-east-1:ACCOUNT_ID:security-group/SECURITY_GROUP_ID"
    }
  ]
}
```

The workflow calls `https://checkip.amazonaws.com`, authorizes that `/32` on port 22, copies the code, runs Compose, and revokes the same `/32` in an `always()` step even when a later step fails. Your own IP from `my_ip` stays in the security group.

### 10. GitHub Actions secrets

Repository: `DeucesDevops/finpulze-payment`. Settings → Secrets and variables → Actions → New repository secret. Add these names and your own values. Do not put the values in git.

| Secret | Value |
| --- | --- |
| `AWS_ROLE_ARN` | ARN of `finpulze-github-actions` |
| `AWS_SECURITY_GROUP_ID` | Terraform output `security_group_id` |
| `SSH_HOST` | Terraform output `public_ip` |
| `SSH_USER` | `ubuntu` |
| `SSH_PRIVATE_KEY` | Full contents of `~/.ssh/finpulze`, including the BEGIN and END lines |

The workflow runs on every push to `main`, and from the Actions tab via "Run workflow". It does not copy `.env`. The deploy step fails if `/opt/finpulze/.env` is missing.

Pinned actions (commit SHA, not a floating tag):

| Action | Version | Commit |
| --- | --- | --- |
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `aws-actions/configure-aws-credentials` | v6.3.2 | `dc15517bef6b1d2dbba9c6871a971c61ecfbc08e` |
| `aquasecurity/trivy-action` | v0.36.0 | `ed142fd0673e97e23eac54620cfb913e5ce36c25` |
| `appleboy/scp-action` | v1.0.0 | `ff85246acaad7bdce478db94a363cd2bf7c90345` |
| `appleboy/ssh-action` | v1.2.5 | `0ff4204d59e8e51228ff73bce53f80d53301dee2` |

If Trivy reports a CRITICAL finding, the job stops before SSH. Update the base image and fix the finding. Do not set the Trivy exit code to 0 to skip the gate.

### 11. Cron, every 12 hours

On the server, as `ubuntu`:

```bash
sudo touch /var/log/finpulze-backup.log
sudo chown ubuntu:ubuntu /var/log/finpulze-backup.log
chmod +x /opt/finpulze/scripts/backup.sh
crontab -e
```

Add this line:

```cron
0 */12 * * * /opt/finpulze/scripts/backup.sh >> /var/log/finpulze-backup.log 2>&1
```

Run it once by hand so the bucket has an object:

```bash
/opt/finpulze/scripts/backup.sh
aws s3 ls "s3://${S3_BUCKET}/postgres/"
```

The script refuses static `AWS_ACCESS_KEY_ID` values from `.env` and uses the instance role.

### 12. Restore test

On the server, after the manual backup. Replace `STAMP` with the timestamp in the object name, such as `2026-12-10_1200`.

```bash
set -a
source /opt/finpulze/.env
set +a
aws s3 cp "s3://${S3_BUCKET}/postgres/backup_STAMP.sql" /tmp/finpulze-restore.sql
docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d postgres -c "DROP DATABASE IF EXISTS finpulze_restore_test;"
docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d postgres -c "CREATE DATABASE finpulze_restore_test;"
docker exec -i finpulze-postgres psql -U "$POSTGRES_USER" -d finpulze_restore_test < /tmp/finpulze-restore.sql
docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d finpulze_restore_test -c "SELECT email, balance, currency FROM users;"
docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d postgres -c "DROP DATABASE finpulze_restore_test;"
rm -f /tmp/finpulze-restore.sql
```

The `SELECT` should include `seed@finpulze.local`. That is the row the API inserts so a dump is not empty.

### 13. Evidence

Take the screenshots listed in `docs/evidence/README.md` and save them next to that file. Do not photograph `.env` or private keys.

## Reflection
