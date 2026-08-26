#!/usr/bin/env bash
#
# Cloud Agent install script for osdu-infrastructure.
#
# Idempotently provisions the repository's pinned toolchain and Go module
# dependencies so the terratest harness (via mage) and the Terraform templates
# are usable end to end. Safe to run repeatedly and on top of a snapshot that
# already contains the tools.
#
# Pinned versions mirror the Azure DevOps pipeline (azure-pipeline.yml):
#   GO_VERSION = 1.12.14
#   TF_VERSION = 0.12.24

set -euo pipefail

GO_VERSION="1.12.14"
TF_VERSION="0.12.24"
GO_INSTALL_DIR="/usr/local/go-${GO_VERSION}"

log() { echo "INFO: $*"; }

# The repo root is the directory containing this script's parent (.cursor/..).
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

###############################
## Go (pinned 1.12.14)       ##
###############################
# Modern Go rejects the old pseudo-versions in this module graph, so the
# repository's pinned Go 1.12.14 is required for `go mod download`/`go test`.
install_go() {
  local current=""
  if [ -x "${GO_INSTALL_DIR}/bin/go" ]; then
    current="$("${GO_INSTALL_DIR}/bin/go" version 2>/dev/null || true)"
  fi
  if [[ "${current}" == *"go${GO_VERSION} "* ]]; then
    log "Go ${GO_VERSION} already installed."
  else
    log "Installing Go ${GO_VERSION}..."
    local tarball="/tmp/go${GO_VERSION}.linux-amd64.tar.gz"
    curl -fsSL --retry 4 -o "${tarball}" "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz"
    sudo rm -rf "${GO_INSTALL_DIR}"
    sudo mkdir -p "${GO_INSTALL_DIR}"
    sudo tar -C "${GO_INSTALL_DIR}" --strip-components=1 -xzf "${tarball}"
    rm -f "${tarball}"
  fi
  # Prefer the pinned Go over any system Go (/usr/local/bin precedes /usr/bin).
  sudo ln -sf "${GO_INSTALL_DIR}/bin/go" /usr/local/bin/go
  sudo ln -sf "${GO_INSTALL_DIR}/bin/gofmt" /usr/local/bin/gofmt
}

###############################
## Terraform (pinned 0.12.24)##
###############################
install_terraform() {
  local current=""
  if command -v terraform >/dev/null 2>&1; then
    current="$(terraform version 2>/dev/null | head -1 || true)"
  fi
  if [[ "${current}" == *"v${TF_VERSION}"* ]]; then
    log "Terraform ${TF_VERSION} already installed."
    return
  fi
  log "Installing Terraform ${TF_VERSION}..."
  local zip="/tmp/terraform_${TF_VERSION}.zip"
  curl -fsSL --retry 4 -o "${zip}" "https://releases.hashicorp.com/terraform/${TF_VERSION}/terraform_${TF_VERSION}_linux_amd64.zip"
  ( cd /tmp && unzip -o -q "${zip}" && sudo mv -f terraform /usr/local/bin/terraform )
  sudo chmod +x /usr/local/bin/terraform
  rm -f "${zip}"
}

install_go
install_terraform
hash -r

log "go:        $(go version)"
log "terraform: $(terraform version | head -1)"

###############################
## Go module dependencies    ##
###############################
export GO111MODULE=on
log "Downloading Go module dependencies (go mod download)..."
go mod download

###############################
## Mage task runner          ##
###############################
# Build the mage binary from the version already pinned in go.mod.
if command -v mage >/dev/null 2>&1; then
  log "mage already installed: $(mage --version 2>/dev/null | head -1)"
else
  log "Building mage task runner..."
  go build -o /tmp/mage github.com/magefile/mage
  sudo mv -f /tmp/mage /usr/local/bin/mage
fi
hash -r
log "mage:      $(mage --version 2>/dev/null | head -1)"

log "osdu-infrastructure environment ready."
