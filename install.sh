#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export SCRIPT_DIR

###############################################################################
# Packages                                                                    #
###############################################################################

echo
echo "Staring automated configuration..."
echo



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
    done <"$SCRIPT_DIR/requirements/linux/requirements.txt"
    if [[ ${#pkgs[@]} -gt 0 ]]; then
      sudo apt-get install -y "${pkgs[@]}"
    fi
  else
    echo
    echo "Skipping: apt packages ($SCRIPT_DIR/linux/requirements.txt not found)"
    echo
  fi

if command -v snap >/dev/null 2>&1; then
    sudo snap install code --classic
    sudo snap install postman
fi

###############################################################################
# Net & DevOps                                                                #
###############################################################################

if [[ -f "$$SCRIPT_DIR/requirements/python/requirements.txt" ]]; then
  echo
  echo "Installing Python packages"
  echo
  VENV="$$HOME/.venv"
  python3 -m venv "$VENV"
  source ~/.venv/bin/activate
  "$VENV/bin/python" -m pip install --upgrade pip
  "$VENV/bin/python" -m pip install -r "$SCRIPT_DIR/requirements/python/requirements.txt"
  echo
  echo "Python packages have been installed."
  echo
fi

if [ -d "/etc/ansible" ]; then
    echo
    echo "Removing /etc/ansible/ in preperation for symlink from repo."
    echo
    sudo rm -rf /etc/ansible
    sudo ln -s $SCRIPT_DIR /etc/
    #sudo rm /etc/hosts
    #sudo cp $SCRIPT_DIR/dns_hosts /etc/hosts
fi

# install desired ansible collections
if command -v ansible-galaxy >/dev/null 2>&1; then
  echo
  echo "Installing Ansible dependencies."
  echo
  ansible-galaxy install -r "$SCRIPT_DIR/requirements/ansible/requirements.yml" --ignore-errors
fi

if [[ ! -d "/etc/rundeck"]]; then
  echo
  echo "Installing RunDeck..."
  echo

  # install rundeck
  curl https://raw.githubusercontent.com/rundeck/packaging/main/scripts/deb-setup.sh 2> /dev/null | sudo bash -s rundeckpro
  sudo apt-get install rundeckpro-enterprise

  # start rundeck
  sudo systemctl daemon-reload
  sudo service rundeckd start
fi

if [[ -d "/srv/tftp"]]; then
    echo
    echo "Configuring tftp..."
    echo

    # backup oriignal config file, ande mak e afew edits 
    sudo cp /etc/default/tftpd-hpa /etc/default/tftpd-hpa.backup
    sudo sed -i 's/TFTP_OPTIONS="--secure"/TFTP_OPTIONS="--secure --create"/' /etc/default/tftpd-hpa
    #sudo sed -i 's/TFTP_DIRECTORY="/srv/tftp"/TFTP_DIRECTORY="srv/tftp"/' /etc/default/tftpd-hpa

    # change permissions on the tftp directory so you can upload files to the directory
    sudo chown -R tftp /srv/tftp

    # restart tftp service
    sudo service tftpd-hpa restart
fi

###############################################################################
# Firewall                                                                    #
###############################################################################

echo "Configuring firewall to allow some ports for the services this node will run..."
echo ""

# allow ssh
sudo ufw allow ssh

# allow tftp port in firewall
sudo ufw allow 69/tcp

# allow rundeck port in firewall
sudo ufw allow 4440/tcp

# enable firewall
sudo ufw enable