#!/usr/bin/env bash
set -euo pipefail

if command -v clamscan >/dev/null 2>&1; then
  echo "ClamAV is already installed: $(clamscan --version 2>/dev/null | head -n1)"
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

install_pkg() {
  if command -v apt-get >/dev/null 2>&1; then
    $SUDO apt-get update -y
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y clamav clamav-daemon
  elif command -v dnf >/dev/null 2>&1; then
    $SUDO dnf install -y clamav clamav-update clamd
  elif command -v yum >/dev/null 2>&1; then
    $SUDO yum install -y clamav clamav-update clamd
  elif command -v zypper >/dev/null 2>&1; then
    $SUDO zypper install -y clamav
  else
    echo "Unsupported package manager, please install clamav manually" >&2
    exit 1
  fi
}

install_pkg
if command -v freshclam >/dev/null 2>&1; then
  $SUDO freshclam >/dev/null 2>&1 || echo "Warning: freshclam failed, you can update the virus database later from the ClamAV page."
fi
echo "ClamAV installed successfully."
