#!/bin/bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root: sudo ./install_k8s.sh"
  exit 1
fi

# Disable swap (required by kubeadm)
swapoff -a
sed -i '/ swap / s/^/#/' /etc/fstab || true

apt-get update --quiet
apt-get install -y --no-install-recommends ca-certificates curl gnupg lsb-release apt-transport-https software-properties-common

# Install Docker CE
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
ARCH=$(dpkg --print-architecture)
DISTRO=$(lsb_release -cs)
echo "deb [arch=${ARCH} signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu ${DISTRO} stable" > /etc/apt/sources.list.d/docker.list
apt-get update --quiet
apt-get install -y --no-install-recommends docker-ce docker-ce-cli containerd.io

# Configure Docker to use systemd as cgroup driver (recommended for kubeadm)
cat > /etc/docker/daemon.json <<'JSON'
{
  "exec-opts": ["native.cgroupdriver=systemd"],
  "log-driver": "json-file",
  "log-opts": {"max-size": "100m"},
  "storage-driver": "overlay2"
}
JSON
mkdir -p /etc/systemd/system/docker.service.d
systemctl daemon-reload
systemctl restart docker
systemctl enable docker

# Install Kubernetes packages (kubeadm, kubelet, kubectl)
curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg | apt-key add -
cat <<'K8S' >/etc/apt/sources.list.d/kubernetes.list
deb https://apt.kubernetes.io/ kubernetes-xenial main
K8S
apt-get update --quiet
apt-get install -y --no-install-recommends kubelet kubeadm kubectl
apt-mark hold kubelet kubeadm kubectl

# Kernel settings for Kubernetes networking
modprobe br_netfilter || true
cat <<'SYSCTL' >/etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-ip6tables = 1
net.bridge.bridge-nf-call-iptables = 1
SYSCTL
sysctl --system || true

# Install C++ compiler and cmake
apt-get install -y --no-install-recommends build-essential cmake

echo "Installation complete. Recommended: reboot the machine and then run 'kubeadm init' on the master node or join with 'kubeadm join'."