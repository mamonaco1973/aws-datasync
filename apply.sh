#!/bin/bash
# ==============================================================================
# apply.sh — build the four phases in order, then validate
#
# Each phase reads the state of the ones before it. Idempotent: a rerun
# changes nothing.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"

# AWS_REGION, if set by the caller, would override AWS_DEFAULT_REGION.
export AWS_DEFAULT_REGION="us-east-1"
export AWS_REGION="us-east-1"

# Ride out a short network drop. Terraform reads this too; 25 is its default.
export AWS_RETRY_MODE="standard"
export AWS_MAX_ATTEMPTS="25"

./check_env.sh

build() {
  terraform -chdir="$1" init -input=false
  terraform -chdir="$1" apply -input=false -auto-approve
}

echo "NOTE: Phase 1, network and Active Directory."
build 01-directory

echo "NOTE: Phase 2, EFS and the Samba gateway."
build 02-servers

# ==============================================================================
# Wait for the data
#
# DataSync mounts the source when a task is created, so the folder and the
# share have to exist by then.
# ==============================================================================

echo "NOTE: Waiting for the gateway to share the sample data."
gateway=$(terraform -chdir=02-servers output -raw gateway_id)
status=""
for _ in $(seq 1 90); do
  status=$(aws ssm get-parameter --name /datasync/efs-ready \
    --query Parameter.Value --output text 2>/dev/null || true)
  [[ "${status}" == *" ${gateway}" ]] && break
  sleep 10
done
if [[ "${status}" != "ready ${gateway}" ]]; then
  echo "ERROR: The gateway's first boot failed or took over 15 minutes."
  echo "       Over SSM, read /root/userdata.log on ${gateway}."
  exit 1
fi

echo "NOTE: Phase 3, the bucket and Way 1 (agentless)."
build 03-datasync

echo "NOTE: Phase 4, the agent and Way 2 (SMB)."
build 04-agent

./validate.sh
