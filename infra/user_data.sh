#!/bin/bash
# Bootstrap a FinPulze EC2 instance: Docker Engine with the Compose plugin,
# Nginx, Certbot's Nginx plugin, and the AWS CLI v2. No application secrets
# are written here. The deploy workflow copies the code; the operator writes
# .env on the server by hand.

set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

retry() {
  local attempt=1
  local max=8
  until "$@"; do
    if [ "$attempt" -ge "$max" ]; then
      echo "Command failed after ${max} attempts: $*" >&2
      return 1
    fi
    echo "Retry ${attempt}/${max}: $*" >&2
    attempt=$((attempt + 1))
    sleep 10
  done
}

retry apt-get update
retry apt-get install -y ca-certificates curl gnupg unzip nginx certbot python3-certbot-nginx gettext-base

install -m 0755 -d /etc/apt/keyrings
retry curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

# shellcheck disable=SC1091
. /etc/os-release
arch="$(dpkg --print-architecture)"
echo "deb [arch=${arch} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
  > /etc/apt/sources.list.d/docker.list

retry apt-get update
retry apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

machine="$(uname -m)"
case "${machine}" in
  x86_64) aws_pkg="awscli-exe-linux-x86_64.zip" ;;
  aarch64) aws_pkg="awscli-exe-linux-aarch64.zip" ;;
  *)
    echo "Unsupported architecture: ${machine}" >&2
    exit 1
    ;;
esac

retry curl -fsSL "https://awscli.amazonaws.com/${aws_pkg}" -o /tmp/awscliv2.zip
unzip -q /tmp/awscliv2.zip -d /tmp
/tmp/aws/install
rm -rf /tmp/aws /tmp/awscliv2.zip

systemctl enable --now docker
rm -f /etc/nginx/sites-enabled/default
systemctl enable --now nginx

install -d -o ubuntu -g ubuntu -m 0750 /opt/finpulze
if id ubuntu >/dev/null 2>&1; then
  usermod -aG docker ubuntu
fi
