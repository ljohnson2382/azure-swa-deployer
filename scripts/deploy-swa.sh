#!/usr/bin/env bash
set -euo pipefail

ENV_NAME="${1:-dev}"
CLIENT="${2:-itzipper}"
LOCATION="${3:-East US 2}"

if ! command -v az >/dev/null 2>&1; then
  echo "Azure CLI is required. Install it first: brew install azure-cli"
  exit 1
fi

if ! command -v gh >/dev/null 2>&1; then
  echo "GitHub CLI is required. Install it first: brew install gh"
  exit 1
fi

if ! az account show >/dev/null 2>&1; then
  echo "You are not logged in to Azure. Run: az login"
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  echo "You are not logged in to GitHub CLI. Run: gh auth login"
  exit 1
fi

if [[ ! -f "infra/staticwebapp.bicep" ]]; then
  echo "Missing infra/staticwebapp.bicep"
  exit 1
fi

REPO_URL="$(gh repo view --json url --jq '.url' 2>/dev/null || true)"
if [[ -z "$REPO_URL" ]]; then
  REPO_URL="$(git remote get-url origin 2>/dev/null || true)"
fi

if [[ -z "$REPO_URL" ]]; then
  echo "Unable to resolve repository URL from GitHub or git remote"
  exit 1
fi

RG_NAME="rg-${CLIENT}-${ENV_NAME}"
SWA_NAME="swa-${CLIENT}-${ENV_NAME}"
PARAM_FILE="infra/parameters-${CLIENT}-${ENV_NAME}.json"

if [[ ! -f "$PARAM_FILE" ]]; then
  cat > "$PARAM_FILE" <<EOF
{
  "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
  "contentVersion": "1.0.0.0",
  "parameters": {
    "clientName": {
      "value": "${CLIENT}"
    },
    "environmentName": {
      "value": "${ENV_NAME}"
    },
    "location": {
      "value": "${LOCATION}"
    },
    "repositoryUrl": {
      "value": "${REPO_URL}"
    },
    "repositoryBranch": {
      "value": "main"
    },
    "appLocation": {
      "value": "/"
    },
    "apiLocation": {
      "value": ""
    },
    "outputLocation": {
      "value": "dist"
    },
    "sku": {
      "value": "Free"
    },
    "tags": {
      "value": {
        "Environment": "${ENV_NAME}",
        "Client": "${CLIENT}",
        "Owner": "loydjohnson",
        "Project": "networkplus-practice-exam"
      }
    },
    "allowConfigFileUpdates": {
      "value": true
    },
    "enterpriseGradeCdnStatus": {
      "value": "Disabled"
    },
    "enableGitHubIntegration": {
      "value": false
    },
    "enableBasicAuth": {
      "value": false
    }
  }
}
EOF
  echo "Created ${PARAM_FILE}"
fi

echo "Deploying infrastructure to ${RG_NAME} (${LOCATION})"
az group create --name "$RG_NAME" --location "$LOCATION" --output none
az deployment group create \
  --resource-group "$RG_NAME" \
  --template-file "infra/staticwebapp.bicep" \
  --parameters "$PARAM_FILE" \
  --name "swa-${CLIENT}-${ENV_NAME}-$(date +%Y%m%d-%H%M%S)" \
  --output none

HOSTNAME="$(az staticwebapp show --name "$SWA_NAME" --resource-group "$RG_NAME" --query defaultHostname -o tsv)"

echo "Syncing SWA deployment token to GitHub secret"
TOKEN="$(az staticwebapp secrets list --name "$SWA_NAME" --resource-group "$RG_NAME" --query properties.apiKey -o tsv)"
if [[ -z "$TOKEN" ]]; then
  echo "Failed to retrieve SWA deployment token"
  exit 1
fi
printf '%s' "$TOKEN" | gh secret set AZURE_STATIC_WEB_APPS_API_TOKEN >/dev/null

echo "Triggering app deployment workflow"
APP_ENV="staging"
if [[ "$ENV_NAME" == "prod" || "$ENV_NAME" == "production" ]]; then
  APP_ENV="production"
fi
WORKFLOW_OUTPUT="$(gh workflow run deploy-manual.yml -f environment="$APP_ENV" 2>&1)"
echo "$WORKFLOW_OUTPUT"

RUN_ID="$(echo "$WORKFLOW_OUTPUT" | sed -n 's#.*/actions/runs/\([0-9][0-9]*\).*#\1#p' | tail -n 1)"
if [[ -z "$RUN_ID" || "$RUN_ID" == "null" ]]; then
  echo "Unable to detect deploy-manual workflow run ID"
  exit 1
fi

echo "Waiting for workflow run ${RUN_ID} to complete"
gh run watch "$RUN_ID" --exit-status

echo "Deployment complete"
echo "Live URL: https://${HOSTNAME}"
