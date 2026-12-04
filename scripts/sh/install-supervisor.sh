#!/usr/bin/env bash
set -euo pipefail

if command -v supervisord >/dev/null 2>&1; then
  echo "Supervisor is already installed: $(supervisord --version 2>/dev/null || echo unknown)"
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

install_pkg() {
  if command -v apt-get >/dev/null 2>&1; then
    $SUDO apt-get update -y
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y supervisor
  elif command -v dnf >/dev/null 2>&1; then
    $SUDO dnf install -y supervisor
  elif command -v yum >/dev/null 2>&1; then
    $SUDO yum install -y supervisor
  elif command -v pacman >/dev/null 2>&1; then
    $SUDO pacman -Sy --noconfirm supervisor
  elif command -v zypper >/dev/null 2>&1; then
    $SUDO zypper install -y supervisor
  else
    echo "Unsupported package manager, please install supervisor manually" >&2
    exit 1
  fi
}

install_pkg
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable supervisor >/dev/null 2>&1 || true
systemctl start supervisor >/dev/null 2>&1 || true
echo "Supervisor installed successfully."
