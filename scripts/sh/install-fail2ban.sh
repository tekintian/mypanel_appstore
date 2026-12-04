#!/usr/bin/env bash
set -euo pipefail

if command -v fail2ban-client >/dev/null 2>&1; then
  echo "Fail2ban is already installed: $(fail2ban-client version 2>/dev/null | head -n1)"
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

install_pkg() {
  if command -v apt-get >/dev/null 2>&1; then
    $SUDO apt-get update -y
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y fail2ban
  elif command -v dnf >/dev/null 2>&1; then
    $SUDO dnf install -y fail2ban fail2ban-firewalld
  elif command -v yum >/dev/null 2>&1; then
    $SUDO yum install -y fail2ban
  elif command -v zypper >/dev/null 2>&1; then
    $SUDO zypper install -y fail2ban
  else
    echo "Unsupported package manager, please install fail2ban manually" >&2
    exit 1
  fi
}

install_pkg
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable fail2ban >/dev/null 2>&1 || true
systemctl start fail2ban >/dev/null 2>&1 || true
echo "Fail2ban installed successfully."
