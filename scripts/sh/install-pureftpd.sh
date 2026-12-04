#!/usr/bin/env bash
set -euo pipefail

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

if command -v pure-ftpd >/dev/null 2>&1 && command -v groupadd >/dev/null 2>&1 && command -v useradd >/dev/null 2>&1; then
  echo "Pure-FTPd and required user tools are already installed."
  exit 0
fi

install_pkg() {
  if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    $SUDO apt-get update -y
    echo "pure-ftpd" | $SUDO -E apt-get install -y -q \
      -o Dpkg::Options::=--force-confdef \
      -o Dpkg::Options::=--force-confold pure-ftpd passwd
  elif command -v dnf >/dev/null 2>&1; then
    $SUDO dnf install -y pure-ftpd shadow-utils
  elif command -v yum >/dev/null 2>&1; then
    $SUDO yum install -y pure-ftpd shadow-utils
  elif command -v zypper >/dev/null 2>&1; then
    $SUDO zypper install -y pure-ftpd
  else
    echo "Unsupported package manager, please install pure-ftpd manually" >&2
    exit 1
  fi
}

install_pkg

for tool in groupadd useradd pure-ftpd; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Required command '$tool' is still missing after installation." >&2
    exit 1
  fi
done

systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable pure-ftpd >/dev/null 2>&1 || true
systemctl start pure-ftpd >/dev/null 2>&1 || true
echo "Pure-FTPd installed successfully."
