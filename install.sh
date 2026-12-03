#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
VENV="$HOME/.venv"

echo
echo "Starting automated configuration..."
echo

###############################################################################
# Packages                                                                    #
###############################################################################

# Install apt-get packages
if [[ -f "$SCRIPT_DIR/requirements/linux/requirements.txt" ]]; then
  echo
  echo "Installing apt packages needed for operation..."
  echo
  sudo apt-get update
  # Strip comments and blank lines, one package per line
  pkgs=()
  while IFS= read -r line; do
    line="${line%%#*}"
    line="$(echo "$line" | xargs)"
    if [[ -n "$line" ]]; then pkgs+=("$line"); fi
  done < "$SCRIPT_DIR/requirements/linux/requirements.txt"
  if [[ ${#pkgs[@]} -gt 0 ]]; then
    if ! sudo apt-get install -y "${pkgs[@]}"; then
      echo
      echo "WARNING: apt packages failed to install (see errors above). Continuing setup."
      echo
    fi
  fi
else
  echo
  echo "Skipping: apt packages ($SCRIPT_DIR/requirements/linux/requirements.txt not found)"
  echo
fi

# Snap packages
if command -v snap >/dev/null 2>&1; then
  echo
  echo "Installing snap packages..."
  echo
  sudo snap install code --classic
  sudo snap install postman
fi

###############################################################################
# Net & DevOps                                                                #
###############################################################################

# Python packages (including Ansible) in a virtual environment
if [[ -f "$SCRIPT_DIR/requirements/python/requirements.txt" ]]; then
  echo
  echo "Installing Python packages"
  echo
  python3 -m venv "$VENV"
  "$VENV/bin/python" -m pip install --upgrade pip
  "$VENV/bin/python" -m pip install -r "$SCRIPT_DIR/requirements/python/requirements.txt"
  echo
  echo "Python packages have been installed."
  echo
else
  echo
  echo "Skipping: Python packages ($SCRIPT_DIR/requirements/python/requirements.txt not found)"
  echo
fi

# Link /etc/ansible to this repo (the old folder is kept as a dated backup)
if [[ "$(readlink /etc/ansible 2>/dev/null || true)" != "$SCRIPT_DIR" ]]; then
  echo
  echo "Linking /etc/ansible to $SCRIPT_DIR"
  echo
  if [[ -e /etc/ansible || -L /etc/ansible ]]; then
    sudo mv /etc/ansible "/etc/ansible.bak.$(date +%Y%m%d%H%M%S)"
  fi
  sudo ln -s "$SCRIPT_DIR" /etc/ansible
else
  echo
  echo "/etc/ansible already linked to this repo."
  echo
fi

# Install desired Ansible roles and collections (ansible-galaxy lives in the venv)
if [[ -x "$VENV/bin/ansible-galaxy" && -f "$SCRIPT_DIR/requirements/ansible/requirements.yml" ]]; then
  echo
  echo "Installing Ansible dependencies."
  echo
  "$VENV/bin/ansible-galaxy" install -r "$SCRIPT_DIR/requirements/ansible/requirements.yml" --ignore-errors
else
  echo
  echo "Skipping: Ansible dependencies (ansible-galaxy or requirements.yml not found)"
  echo
fi

# Rundeck
if [[ ! -d /etc/rundeck ]]; then
  echo
  echo "Installing Rundeck..."
  echo
  curl -fsSL https://raw.githubusercontent.com/rundeck/packaging/main/scripts/deb-setup.sh | sudo bash -s rundeck
  sudo apt-get install -y rundeck

  # Start Rundeck now and on every boot
  sudo systemctl daemon-reload
  sudo systemctl enable --now rundeckd
else
  echo
  echo "Rundeck already installed."
  echo
fi

# TFTP server (tftpd-hpa creates /srv/tftp when installed)
if [[ -d /srv/tftp ]]; then
  echo
  echo "Configuring tftp..."
  echo

  # Back up the original config once, then allow uploads of new files
  if [[ ! -f /etc/default/tftpd-hpa.backup ]]; then
    sudo cp /etc/default/tftpd-hpa /etc/default/tftpd-hpa.backup
  fi
  sudo sed -i 's/TFTP_OPTIONS="--secure"/TFTP_OPTIONS="--secure --create"/' /etc/default/tftpd-hpa

  # Let the tftp service write to the directory so devices can upload files
  sudo chown -R tftp:tftp /srv/tftp

  sudo systemctl restart tftpd-hpa
else
  echo
  echo "Skipping: tftp (/srv/tftp not found; is tftpd-hpa installed?)"
  echo
fi

###############################################################################
# Firewall                                                                    #
###############################################################################

if command -v ufw >/dev/null 2>&1; then
  echo
  echo "Configuring firewall to allow some ports for the services this node will run..."
  echo

  # allow ssh
  sudo ufw allow ssh

  # allow tftp in firewall (TFTP runs over UDP)
  sudo ufw allow 69/udp

  # allow rundeck web interface in firewall
  sudo ufw allow 4440/tcp

  # enable firewall without the "may disrupt ssh connections" prompt
  sudo ufw --force enable
fi

echo
echo "Setup complete."
echo