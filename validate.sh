#!/bin/bash
# ==============================================================================
# validate.sh — run both ways four times and check what really reached S3
#
#   Sync 1  everything            Sync 3  one file added, one deleted
#   Sync 2  nothing changed       Sync 4  one file edited, one chmod
#
# Both ways read the same files at the same moment, so any difference in S3
# comes from the way and not from the data. Takes about 9 minutes, most of
# it DataSync starting tasks. Safe to rerun: it resets its own files in
# demo/ first and touches nothing else.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"

export AWS_DEFAULT_REGION="us-east-1"
export AWS_REGION="us-east-1"

# Ride out a short network drop. Terraform reads this too; 25 is its default.
export AWS_RETRY_MODE="standard"
export AWS_MAX_ATTEMPTS="25"

# ==============================================================================
# LAB VALUES
# ==============================================================================

out() { terraform -chdir="$1" output -raw "$2" 2>/dev/null || true; }

gateway=$(out 02-servers gateway_id)
bucket=$(out 03-datasync bucket)
log_group=$(out 03-datasync log_group)
agent=$(out 04-agent agent_arn)
declare -A task=(
  [efs]=$(out 03-datasync task_arn)
  [smb]=$(out 04-agent task_arn)
)
if [[ "${task[efs]}" != arn:* || "${task[smb]}" != arn:* ]]; then
  echo "ERROR: The lab is not deployed. Run ./apply.sh first."
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT

# ==============================================================================
# HELPERS
# ==============================================================================

# on_gateway SCRIPT: run it there as root over SSM, print its output. Fails
# if the script does, so a change that did not happen cannot look like one.
on_gateway() {
  local id status
  id=$(aws ssm send-command --instance-ids "${gateway}" \
    --document-name AWS-RunShellScript \
    --parameters "$(jq -cn --arg s "set -eu
$1" '{commands: [$s]}')" --query Command.CommandId --output text)
  aws ssm wait command-executed --command-id "${id}" \
    --instance-id "${gateway}" 2>/dev/null || true
  aws ssm get-command-invocation --command-id "${id}" \
    --instance-id "${gateway}" --output json >"${work}/ssm.json"
  status=$(jq -r .Status "${work}/ssm.json")
  if [[ "${status}" != "Success" ]]; then
    echo "ERROR: A command on the gateway ended as ${status}:" >&2
    jq -r .StandardErrorContent "${work}/ssm.json" >&2
    return 1
  fi
  jq -r .StandardOutputContent "${work}/ssm.json"
}

# sync N TITLE: start both tasks, wait for both, keep both results.
sync() {
  local n=$1 way status busy
  echo ""
  echo "Sync ${n}: $2"
  for way in efs smb; do
    aws datasync start-task-execution --task-arn "${task[${way}]}" \
      --query TaskExecutionArn --output text >"${work}/${way}${n}.arn"
  done
  for _ in $(seq 1 180); do
    busy=no
    for way in efs smb; do
      aws datasync describe-task-execution --output json \
        --task-execution-arn "$(cat "${work}/${way}${n}.arn")" \
        >"${work}/${way}${n}.json" || true # asked again in 5 seconds
      status=$(jq -r .Status "${work}/${way}${n}.json")
      [[ "${status}" == "SUCCESS" || "${status}" == "ERROR" ]] || busy=yes
    done
    [[ "${busy}" == "no" ]] && break
    sleep 5
  done
  for way in efs smb; do
    jq -r --arg way "${way}" '"  \($way)  \(.Status)  transferred \(.FilesTransferred)"
      + "  verified \(.FilesVerified)  deleted \(.FilesDeleted)"
      + "  skipped \(.FilesSkipped)"' "${work}/${way}${n}.json"
  done
}

# got WAY N FIELD: one number from a sync's result.
got() { jq -r --arg f "$3" '.[$f] // "none"' "${work}/$1$2.json"; }

meta() {
  aws s3api head-object --bucket "${bucket}" --key "$1" \
    --query Metadata --output json
}
field() { jq -r --arg k "$2" '.[$k] // "none"' <<<"$1"; }

results=()
failed=0
check() {
  local name=$1 detail=$2 status=FAIL
  shift 2
  if "$@"; then status=PASS; else failed=$((failed + 1)); fi
  results+=("$(printf '%-3s %-21s %-50s %s' \
    "$((${#results[@]} + 1))" "${name}" "${detail:0:50}" "${status}")")
}

# all A B [C D ...]: every pair is equal.
all() {
  while (($#)); do
    [[ "$1" == "$2" ]] || return 1
    shift 2
  done
}

# ==============================================================================
# THE FOUR SYNCS
# ==============================================================================

echo "NOTE: Preparing demo/ on the gateway."
read -r kept git_files < <(on_gateway '
cd /efs/projects/demo
rm -f added.txt
echo "version 1" > change-me.txt
echo "delete me" > delete-me.txt
echo "same bytes, new mode" > chmod-me.txt
touch report.txt
chown root:mcloud-users change-me.txt delete-me.txt chmod-me.txt
chmod 644 change-me.txt delete-me.txt chmod-me.txt
cd ..
kept=$(find . -name .git -prune -o -print | wc -l)
git=$(find . -path "*/.git/*" -type f | wc -l)
echo "$kept $git"')
echo "NOTE: ${kept} files and folders to copy, ${git_files} files under .git to skip."

sync 1 "the first copy"

keys=$(aws s3api list-objects-v2 --bucket "${bucket}" \
  --query 'Contents[].Key' --output json)
count() { jq --arg p "$1" --arg s "$2" \
  '[.[] | select(startswith($p) and contains($s))] | length' <<<"${keys}"; }

sync 2 "nothing changed"

on_gateway 'cd /efs/projects/demo
echo "new file" > added.txt
rm delete-me.txt' >/dev/null
sync 3 "one file added, one deleted"

on_gateway 'cd /efs/projects/demo
echo "version 2" > change-me.txt
chmod 600 chmod-me.txt' >/dev/null
sync 4 "one file edited, one chmod"

# ==============================================================================
# WHAT REACHED S3
# ==============================================================================

echo ""
echo "NOTE: Reading objects, versions, reports and logs."

on_gateway 'export PATH="$PATH:/snap/bin"
login=$(mktemp)
trap "rm -f $login" EXIT
aws secretsmanager get-secret-value --region us-east-1 \
  --secret-id datasync/jsmith --query SecretString --output text \
  | jq -r "\"username = jsmith\npassword = \(.password)\ndomain = MCLOUD\"" >"$login"
stat -c "%u %g %a" /efs/projects/demo/report.txt
smbcacls //localhost/projects demo/report.txt -A "$login" 2>/dev/null \
  | grep -E "^(OWNER|GROUP|ACL)"' >"${work}/source.txt"
read -r src_uid src_gid src_mode <"${work}/source.txt"

efs_meta=$(meta efs/demo/report.txt)
smb_meta=$(meta smb/demo/report.txt)

# versions KEY: how many copies of one object the bucket holds.
versions() {
  aws s3api list-object-versions --bucket "${bucket}" --prefix "$1" \
    --query 'length(Versions)' --output text
}
efs_edit=$(versions efs/demo/change-me.txt)
smb_edit=$(versions smb/demo/change-me.txt)

# The newest entry for the deleted file: a delete marker, not a version.
marker() {
  aws s3api list-object-versions --bucket "${bucket}" --prefix "$1" \
    --query 'DeleteMarkers[?IsLatest] | length(@)' --output text
}
efs_gone=$(marker efs/demo/delete-me.txt)
smb_gone=$(marker smb/demo/delete-me.txt)

# The SMB task's own report on report.txt, from the first sync.
execution=$(cat "${work}/smb1.arn")
aws s3 cp --quiet --recursive "s3://${bucket}/reports/smb/" "${work}/reports" \
  --exclude '*' --include "*/${execution##*/}/*files-verified*"
report=$(find "${work}/reports" -name '*files-verified*' -exec cat {} + \
  | jq -c '.Verified[] | select(.RelativePath == "/demo/report.txt")' | tail -n 1)
verdict=$(jq -r '.VerifyStatus' <<<"${report}")
same=$(jq -r '.SrcChecksum == .DstChecksum' <<<"${report}")
saw_mode=$(jq -r '.SrcMetadata | has("Mode")' <<<"${report}")

streams=$(aws logs describe-log-streams --log-group-name "${log_group}" \
  --query 'length(logStreams)' --output text)

# ==============================================================================
# CHECKS
# ==============================================================================

status=$(aws datasync describe-agent --agent-arn "${agent}" \
  --query Status --output text)
check "Agent" "one agent, ${status}" all "${status}" ONLINE

for way in efs smb; do
  label="Way 1 (EFS)"
  [[ "${way}" == "smb" ]] && label="Way 2 (SMB)"
  moved=$(got "${way}" 1 FilesTransferred)
  verified=$(got "${way}" 1 FilesVerified)
  check "${label}: copy" "SUCCESS, ${moved} transferred, ${verified} verified" \
    all "$(got "${way}" 1 Status)" SUCCESS "${moved}" "${verified}"
done

in_efs=$(count efs/ "")
in_smb=$(count smb/ "")
check "Same objects" "source ${kept}, efs/ ${in_efs}, smb/ ${in_smb}" \
  all "${in_efs}" "${kept}" "${in_smb}" "${kept}"

git_keys=$(count "" /.git/)
check ".git filtered out" "${git_files} files at the source, ${git_keys} in S3" \
  all "${git_keys}" 0

a=$(got efs 2 FilesTransferred) b=$(got smb 2 FilesTransferred)
check "Nothing changed" "EFS copied ${a}, SMB copied ${b}" all "${a}" 0 "${b}" 0

# Two, not one: a new file changes its folder's time, and the folder is an
# object in S3 too.
a=$(got efs 3 FilesTransferred) b=$(got smb 3 FilesTransferred)
check "One file added" "EFS ${a}, SMB ${b} (the file and its folder)" \
  all "${a}" 2 "${b}" 2

a=$(got efs 3 FilesDeleted) b=$(got smb 3 FilesDeleted)
check "One file deleted" "EFS ${a}, SMB ${b}; old version still in S3" \
  all "${a}" 1 "${b}" 1 "${efs_gone}" 1 "${smb_gone}" 1

check "Edit = new version" "change-me.txt: efs/ ${efs_edit}, smb/ ${smb_edit} versions" \
  test "${efs_edit}" -ge 2 -a "${smb_edit}" -ge 2

# Sync 4 had one edit and one chmod. SMB has no modes, so it saw one change.
a=$(got efs 4 FilesTransferred) b=$(got smb 4 FilesTransferred)
check "chmod is a change?" "EFS copied ${a}, SMB ${b}: it saw only the edit" \
  all "${a}" 2 "${b}" 1

uid=$(field "${efs_meta}" file-owner)
gid=$(field "${efs_meta}" file-group)
mode=$(field "${efs_meta}" file-permissions)
check "Way 1 metadata" "owner ${uid}:${gid}, mode ${mode}: kept" \
  all "${uid}" "${src_uid}" "${gid}" "${src_gid}" "${mode}" "100${src_mode}"

uid=$(field "${smb_meta}" file-owner)
gid=$(field "${smb_meta}" file-group)
mode=$(field "${smb_meta}" file-permissions)
check "Way 2 metadata" "owner ${uid}:${gid}, mode ${mode}: lost" \
  all "${uid}" 65534 "${gid}" 65534 "${mode}" 100644

a=$(field "${efs_meta}" file-mtime) b=$(field "${smb_meta}" file-mtime)
check "Modified time" "the same on both ways" all "${a}" "${b}"

check "Verified, not equal" "Way 2: ${verdict}, same checksum, no mode compared" \
  all "${verdict}" SUCCESS "${same}" true "${saw_mode}" false

schedule=$(aws datasync describe-task --task-arn "${task[efs]}" \
  --query 'Schedule.[ScheduleExpression,Status]' --output text | tr '\t' ' ')
check "Schedule" "${schedule}" all "${schedule}" "rate(1 hour) DISABLED"

check "Logs" "${log_group}, ${streams} streams, one per run" \
  test "${streams}" -ge 8

# ==============================================================================
# REPORT
# ==============================================================================

echo ""
echo "===================================================================="
echo "AWS DataSync, agentless and with an agent - Validation"
echo "===================================================================="
printf '%-3s %-21s %-50s %s\n' "#" "Check" "Result" ""
printf '%s\n' "${results[@]}"

echo ""
echo "demo/report.txt at the source"
echo "  on disk: owner ${src_uid}, group ${src_gid}, mode ${src_mode}"
sed '1d; /^$/d; s/^/  Windows: /' "${work}/source.txt"
echo "in S3, through EFS"
jq -r 'to_entries[] | select(.key | startswith("file-"))
  | "  \(.key): \(.value)"' <<<"${efs_meta}" | sort
echo "in S3, through SMB"
jq -r 'to_entries[] | select(.key | startswith("file-"))
  | "  \(.key): \(.value)"' <<<"${smb_meta}" | sort

echo ""
echo "Bucket:  s3://${bucket}/ (efs/, smb/, reports/)"
echo "Logs:    aws logs tail ${log_group} --since 1h"

echo ""
if [[ "${failed}" -gt 0 ]]; then
  echo "ERROR: ${failed} of ${#results[@]} checks failed."
  exit 1
fi
echo "All ${#results[@]} checks passed"
