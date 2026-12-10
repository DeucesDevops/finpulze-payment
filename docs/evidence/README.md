# Evidence screenshots (D1–D10)

Put one screenshot in this folder for each deliverable. Use the file names below. Crop or cover every secret: `.env` values, private keys, AWS access keys, and the GitHub secret values. Public resource ids (Elastic IP, bucket name, instance id, security group id) are fine to show.

| ID | What the screenshot must show | File |
| --- | --- | --- |
| D1 | The API is up and the wallet is in Postgres. Include `/health` (`database: ok`) and `/api/v1/wallet?email=seed@finpulze.local`, plus a `psql` query that shows the seeded `users` row. | `D1-app-postgres.png` |
| D2 | Docker Compose published ports bound to loopback only. Show `docker compose ps` and either `docker compose port` or `ss` with `127.0.0.1:8000` and `127.0.0.1:5432`. | `D2-compose-localhost.png` |
| D3 | `requirements.txt` listing `python-dotenv`, `sqlalchemy`, and `psycopg`. | `D3-requirements.png` |
| D4 | `.env.example` with names and empty values, and `git check-ignore -v .env` proving the real env file is ignored. Do not open `.env`. | `D4-env-example.png` |
| D5 | `.gitignore` covering `.env`, `*.tfstate*`, `.terraform/`, `*.pem`, `*.key`, and `id_*`. | `D5-gitignore.png` |
| D6 | Terraform is valid, and after apply the AWS console shows the Ubuntu instance, the security group (22 only from your IP, 80 and 443 open, no 8000), the private bucket (encryption, versioning, public access block), and the CloudWatch alarm dimension `InstanceId`. | `D6-terraform.png` |
| D7 | `nginx/finpulze.conf` with `proxy_pass http://127.0.0.1:8000`, the DuckDNS `server_name`, and the marked `certbot --nginx` placeholder. After Certbot, a second shot of the HTTPS site is enough. | `D7-nginx-certbot.png` |
| D8 | `crontab -l` showing the 12-hour line, an S3 object under `postgres/backup_*.sql`, and the restore-test `SELECT` returning the seeded wallet row. | `D8-backup-restore.png` |
| D9 | A GitHub Actions run on `main` whose Trivy step fails the job on CRITICAL findings, then the SCP and SSH steps running `docker compose up -d --build`. Also show the repository secrets page with names only: `AWS_ROLE_ARN`, `AWS_SECURITY_GROUP_ID`, `SSH_HOST`, `SSH_USER`, `SSH_PRIVATE_KEY`. | `D9-github-actions.png` |
| D10 | This folder after D1–D9 are saved, so a reviewer can see the evidence pack is complete. | `D10-evidence-pack.png` |

The top-level `README.md` explains how each D is met and the commands that produce these screenshots. The Reflection section in that file is intentionally empty for the project owner to write.
