#!/usr/bin/env bash
set -euo pipefail

CLIENT="${1:-itzipper}"
LOCATION="${2:-East US 2}"
CONFIRM_FLAG="${3:-}"

if [[ "${CONFIRM_FLAG}" != "--yes" ]]; then
  echo "You are about to deploy to PRODUCTION."
  echo "Client: ${CLIENT}"
  echo "Location: ${LOCATION}"
  echo
  read -r -p "Type 'deploy-prod' to continue: " ACK
  if [[ "${ACK}" != "deploy-prod" ]]; then
    echo "Cancelled."
    exit 1
  fi
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"${SCRIPT_DIR}/deploy-swa.sh" prod "${CLIENT}" "${LOCATION}"
