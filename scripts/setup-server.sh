#!/usr/bin/env bash
# One-time provisioning for a fresh Ubuntu server. Run as root: sudo ./setup-server.sh
# Idempotent: safe to run again.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run as root"; exit 1; }
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> Installing packages"
apt-get update -y
apt-get install -y nginx ufw curl ca-certificates
if ! command -v node >/dev/null; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs
fi

echo "==> Creating service user"
id cloudforge >/dev/null 2>&1 || useradd --system --user-group --no-create-home --shell /usr/sbin/nologin cloudforge

echo "==> Directories and permissions"
install -d -o root -g root -m 755 /opt/cloudforge /opt/cloudforge/releases /etc/cloudforge /opt/cloudforge-ops
cp -r "${REPO_DIR}/scripts" /opt/cloudforge-ops/
install -m 640 -o root -g cloudforge "${REPO_DIR}/config/cloudforge.env" /etc/cloudforge/cloudforge.env

echo "==> systemd unit"
install -m 644 "${REPO_DIR}/config/cloudforge.service" /etc/systemd/system/cloudforge.service
systemctl daemon-reload
systemctl enable cloudforge

echo "==> Nginx reverse proxy"
install -m 644 "${REPO_DIR}/config/nginx-cloudforge.conf" /etc/nginx/sites-available/cloudforge
ln -sfn /etc/nginx/sites-available/cloudforge /etc/nginx/sites-enabled/cloudforge
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx

echo "==> Firewall (SSH + HTTP only)"
ufw allow 22/tcp
ufw allow 80/tcp
ufw --force enable

echo "==> Logrotate"
install -m 644 "${REPO_DIR}/config/logrotate-cloudforge" /etc/logrotate.d/cloudforge

echo "==> Allow the deploy user to restart only this service"
echo "%sudo ALL=(root) NOPASSWD: /usr/bin/systemctl restart cloudforge" > /etc/sudoers.d/cloudforge-deploy
chmod 440 /etc/sudoers.d/cloudforge-deploy
visudo -cf /etc/sudoers.d/cloudforge-deploy

echo "Done. Deploy a release with: /opt/cloudforge-ops/scripts/deploy.sh release.tar.gz"
