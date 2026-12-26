#!/bin/bash
# ==============================================================================
# check_env.sh — stop early if a tool or the AWS login is missing
# ==============================================================================

set -euo pipefail

export AWS_DEFAULT_REGION="us-east-1"
export AWS_REGION="us-east-1"

for tool in aws terraform jq curl git; do
  if ! command -v "${tool}" >/dev/null; then
    echo "ERROR: ${tool} is not installed or not in PATH."
    exit 1
  fi
  echo "NOTE: Found ${tool}"
done

if ! aws sts get-caller-identity >/dev/null; then
  echo "ERROR: The AWS CLI cannot sign in. Check your credentials."
  exit 1
fi
echo "NOTE: AWS login works."
