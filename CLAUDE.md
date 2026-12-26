# aws-datasync

One set of files on EFS, copied to S3 by DataSync two ways: agentless (EFS
location) and with an agent (SMB location). Terraform only, in four phases;
each reads the state of the earlier ones.

## Layout

- `check_env.sh`: tools and AWS login
- `apply.sh`: four phases, waits for the gateway between 2 and 3, validates
- `validate.sh`: four syncs of both tasks, then the checks
- `destroy.sh`: cancels runs, destroys in reverse, checks for leftovers
- `01-directory/`: VPC, passwords, mini-AD
- `02-servers/`: EFS, Samba gateway, the `/datasync/efs-ready` flag
- `03-datasync/`: bucket, role, logs, `way1-efs.tf`
- `04-agent/`: `agent.tf` (activation), `way2-smb.tf`

## Things to know

- The gateway sets `/datasync/efs-ready` to `ready <instance ID>` or
  `failed <instance ID>`. Its log is `/root/userdata.log`.
- `aws_datasync_agent` fetches the activation key from port 80 of the agent's
  public IP, so Terraform must run where that address is reachable.
- An SMB location's `subdirectory` starts with the share name, not a path.
- With an SMB source, `uid`, `gid` and `posix_permissions` must be `NONE`.
- Adding or deleting a file counts as two transfers: the file and its folder.
- `chmod` is a change for EFS and not for SMB. `validate.sh` relies on it.
- The schedule is `DISABLED` so that a run cannot start during `validate.sh`.

## House rules

- Comments are at most 80 characters wide and explain why, not what.
- Files and sections open with `# ====` headers, 80 wide.
- Every script uses `set -euo pipefail` and is safe to rerun.
- Resources carry the tag `Lab = aws-datasync`; names start with `datasync-`.
  The leftover check depends on both.
- No personal email addresses anywhere.
