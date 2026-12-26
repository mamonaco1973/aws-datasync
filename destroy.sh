#!/bin/bash
# ==============================================================================
# destroy.sh — remove the four phases in reverse, then prove nothing is left
#
# Terraform made everything, the agent's registration included, so there is
# nothing to clean up by hand. Safe to rerun.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"

export AWS_DEFAULT_REGION="us-east-1"
export AWS_REGION="us-east-1"

# Ride out a short network drop. Terraform reads this too; 25 is its default.
export AWS_RETRY_MODE="standard"
export AWS_MAX_ATTEMPTS="25"

deployed() {
  [[ -n "$(terraform -chdir="$1" state list 2>/dev/null || true)" ]]
}

# ==============================================================================
# STOP WHAT IS RUNNING
#
# DataSync refuses to delete a task that has an execution in progress.
# ==============================================================================

for dir in 03-datasync 04-agent; do
  deployed "${dir}" || continue
  task=$(terraform -chdir="${dir}" output -raw task_arn 2>/dev/null || true)
  [[ "${task}" == arn:* ]] || continue
  running=$(aws datasync list-task-executions --task-arn "${task}" \
    --query 'TaskExecutions[?Status!=`SUCCESS` && Status!=`ERROR`].TaskExecutionArn' \
    --output text)
  for execution in ${running}; do
    echo "NOTE: Cancelling ${execution##*/}"
    aws datasync cancel-task-execution --task-execution-arn "${execution}"
    for _ in $(seq 1 60); do
      status=$(aws datasync describe-task-execution \
        --task-execution-arn "${execution}" --query Status --output text || true)
      [[ "${status}" == "ERROR" || "${status}" == "SUCCESS" ]] && break
      sleep 5
    done
  done
done

# ==============================================================================
# DESTROY
# ==============================================================================

for dir in 04-agent 03-datasync 02-servers 01-directory; do
  if deployed "${dir}"; then
    echo "NOTE: Destroying ${dir}."
    terraform -chdir="${dir}" init -input=false
    terraform -chdir="${dir}" destroy -input=false -auto-approve
  else
    echo "NOTE: ${dir} has nothing deployed."
  fi
done

# ==============================================================================
# LEFTOVERS
#
# Asks AWS, not Terraform, so it also catches what a lost state file would
# hide. A call that fails stops the script: "could not look" must not read
# as "nothing left".
# ==============================================================================

echo "NOTE: Checking for leftovers."

tag="Name=tag:Lab,Values=aws-datasync"
found=""

add() {
  if [[ -n "$2" && "$2" != "None" ]]; then
    found+="  $1: $(tr '\n\t' '  ' <<<"$2")"$'\n'
  fi
}

add "DataSync task" "$(aws datasync list-tasks \
  --query "Tasks[?starts_with(Name, 'datasync-')].Name" --output text)"
add "DataSync agent" "$(aws datasync list-agents \
  --query "Agents[?Name=='datasync-agent'].AgentArn" --output text)"

# Locations have no name of their own, only tags.
locations=$(aws datasync list-locations \
  --query 'Locations[].LocationArn' --output text)
for location in ${locations}; do
  [[ "${location}" == "None" ]] && continue
  add "DataSync location" "$(aws datasync list-tags-for-resource \
    --resource-arn "${location}" \
    --query "Tags[?Key=='Lab' && Value=='aws-datasync'].Value" --output text)"
done

add "EC2 instance" "$(aws ec2 describe-instances --filters "${tag}" \
  "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)"
add "EBS volume" "$(aws ec2 describe-volumes --filters "${tag}" \
  --query 'Volumes[].VolumeId' --output text)"
add "NAT gateway" "$(aws ec2 describe-nat-gateways --filter "${tag}" \
  "Name=state,Values=pending,available,deleting" \
  --query 'NatGateways[].NatGatewayId' --output text)"
add "Elastic IP" "$(aws ec2 describe-addresses --filters "${tag}" \
  --query 'Addresses[].AllocationId' --output text)"
add "VPC" "$(aws ec2 describe-vpcs --filters "${tag}" \
  --query 'Vpcs[].VpcId' --output text)"
add "EFS file system" "$(aws efs describe-file-systems \
  --query "FileSystems[?Name=='datasync-efs'].FileSystemId" --output text)"
add "S3 bucket" "$(aws s3api list-buckets \
  --query "Buckets[?starts_with(Name, 'datasync-lab-')].Name" --output text)"
add "Secret" "$(aws secretsmanager list-secrets \
  --filters Key=name,Values=datasync/ --query 'SecretList[].Name' --output text)"
add "SSM parameter" "$(aws ssm describe-parameters \
  --parameter-filters "Key=tag:Lab,Values=aws-datasync" \
  --query 'Parameters[].Name' --output text)"
add "Log group" "$(aws logs describe-log-groups \
  --log-group-name-prefix /datasync/lab \
  --query 'logGroups[].logGroupName' --output text)"
add "Log policy" "$(aws logs describe-resource-policies \
  --query "resourcePolicies[?policyName=='datasync-lab-logs'].policyName" \
  --output text)"
add "IAM role" "$(aws iam list-roles \
  --query "Roles[?starts_with(RoleName, 'datasync-')].RoleName" --output text)"

if [[ -n "${found}" ]]; then
  echo "ERROR: Leftovers found:"
  printf '%s' "${found}"
  exit 1
fi
echo "NOTE: Nothing left in AWS. Teardown complete."
