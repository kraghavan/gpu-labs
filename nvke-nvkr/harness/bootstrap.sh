#!/usr/bin/env bash
# Install the quickstart-local prerequisites on Ubuntu 24.04. Run as root ON the VM.
# Versions follow upstream pins in make/tool-versions.mk and docs/overview/supported-platforms.md
# at the NVKE commit under test. Tilt has no upstream pin; the installed version is recorded.
# Creates user `nvke` (passwordless sudo, docker group) so Docker runs without sudo, as the docs require.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

GO_VERSION=1.27.4
KIND_VERSION=v0.32.0
KUBECTL_VERSION=v1.36.0
HELM_VERSION=v4.2.4
ARCH=amd64

apt-get update -q
apt-get install -y -q ca-certificates curl git make gcc build-essential jq netcat-openbsd dpkg-dev tmux

# Docker Engine with BuildKit (official repo; Ubuntu's docker.io lacks the buildx plugin)
if ! command -v docker >/dev/null; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  . /etc/os-release
  echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -q
  apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin
fi

# Go
if [[ "$(/usr/local/go/bin/go version 2>/dev/null)" != *"go$GO_VERSION "* ]]; then
  curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${ARCH}.tar.gz" -o /tmp/go.tgz
  rm -rf /usr/local/go && tar -C /usr/local -xzf /tmp/go.tgz && rm /tmp/go.tgz
fi
echo 'export PATH=/usr/local/go/bin:$HOME/go/bin:$PATH' > /etc/profile.d/go.sh

# kind, kubectl, helm
curl -fsSLo /usr/local/bin/kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-${ARCH}"
curl -fsSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${ARCH}/kubectl"
chmod +x /usr/local/bin/kind /usr/local/bin/kubectl
curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-${ARCH}.tar.gz" | tar -xz -C /tmp
install -m 0755 "/tmp/linux-${ARCH}/helm" /usr/local/bin/helm && rm -rf "/tmp/linux-${ARCH}"

# tilt (no upstream pin)
command -v tilt >/dev/null || curl -fsSL https://raw.githubusercontent.com/tilt-dev/tilt/master/scripts/install.sh | bash

# Non-root user for the run
id nvke >/dev/null 2>&1 || useradd -m -s /bin/bash nvke
usermod -aG docker nvke
echo 'nvke ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/nvke && chmod 440 /etc/sudoers.d/nvke
mkdir -p /home/nvke/.ssh && cp /root/.ssh/authorized_keys /home/nvke/.ssh/ && chown -R nvke:nvke /home/nvke/.ssh && chmod 700 /home/nvke/.ssh

echo "--- tool versions"
PATH=/usr/local/go/bin:$PATH
{
  echo "os: $(. /etc/os-release; echo "$PRETTY_NAME")"; echo "kernel: $(uname -r)"
  docker version --format 'docker: {{.Server.Version}}'; docker buildx version
  go version; kind version; kubectl version --client | head -1; helm version --short; tilt version
  jq --version; git --version; make --version | head -1; gcc --version | head -1
} | tee /root/tool-versions.txt
