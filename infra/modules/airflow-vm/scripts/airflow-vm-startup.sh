#!/usr/bin/env bash
# Startup script for the Airflow VM (compute.tf). GCE runs it as root on every boot, so
# every step is safe to re-run:
#   1. the data disk (Postgres data): formatted on first boot only, mounted every boot
#   2. Docker Engine and the Compose plugin: installed once, from Docker's apt repository
set -euo pipefail

# ---- 1. Data disk ----
DISK=/dev/disk/by-id/google-airflow-data
MOUNT=/mnt/disks/data

# Never reformat a disk that already has a filesystem: that would wipe the database
if ! blkid "$DISK" >/dev/null 2>&1; then
  echo "formatting $DISK (first boot)"
  mkfs.ext4 -m 0 -E lazy_itable_init=0,lazy_journal_init=0,discard "$DISK"
fi
mkdir -p "$MOUNT"
uuid="$(blkid -s UUID -o value "$DISK")"
# nofail: the VM still boots if the disk is ever detached
grep -q "$uuid" /etc/fstab || echo "UUID=$uuid $MOUNT ext4 discard,defaults,nofail 0 2" >> /etc/fstab
mountpoint -q "$MOUNT" || mount "$MOUNT"
mkdir -p "$MOUNT/postgres"

# ---- 2. Docker ----
if command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
  echo "docker and compose already installed"
  exit 0
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl git

install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
. /etc/os-release
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/debian ${VERSION_CODENAME} stable" \
  > /etc/apt/sources.list.d/docker.list

apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker

docker --version
docker compose version
