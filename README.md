# AWS DataSync: with and without an agent

**The same files, copied to S3 by AWS DataSync in two ways.** Way 1 reads
Amazon EFS directly and needs no server. Way 2 reads the same files through a
Samba share and needs a DataSync agent. Both tasks report every file as
verified, yet the objects in S3 are not the same: **verified is not
identical**. `validate.sh` shows where they differ, with real output.

| | Way 1: agentless | Way 2: with an agent |
|---|---|---|
| **Source** | Amazon EFS, `/projects` | SMB share `/projects` on a Samba gateway |
| **Who mounts it** | DataSync, through its own network interfaces in the VPC | the agent, as the AD user `svc-datasync` |
| **Server to run** | none | one `t3.2xlarge` |
| **Use it for** | storage in AWS that DataSync can mount (EFS, FSx, S3) | file servers DataSync cannot reach: SMB, NFS or object storage you run |
| **Terraform** | `03-datasync/way1-efs.tf` | `04-agent/agent.tf`, `04-agent/way2-smb.tf` |
| **Lands in** | `s3://<bucket>/efs/` | `s3://<bucket>/smb/` |

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="architecture-dark.svg">
  <img alt="One set of files on Amazon EFS is copied to one S3 bucket in two ways. Way 1: AWS DataSync mounts EFS itself over NFS, with no agent. Way 2: a Samba gateway mounts the same EFS and shares it over SMB; a DataSync agent on EC2 mounts that share and sends the data to DataSync over HTTPS. DataSync assumes an IAM role to write to the prefixes efs, smb and reports in the versioned bucket, and logs to CloudWatch. The gateway joins a Samba mini-AD domain, reads its join password from Secrets Manager, and sets an SSM parameter when the data is ready. apply.sh runs Terraform, which activates the agent over port 80 and gives the SMB location its login. A NAT gateway gives the private subnet outbound access." src="architecture-light.svg">
</picture>

Regenerate with `python3 make_diagram.py`.

- **`01-directory/`**: the VPC, NAT gateway, passwords, and a Samba domain
  controller from [module-aws-mini-ad](https://github.com/mamonaco1973/module-aws-mini-ad).
- **`02-servers/`**: EFS and the gateway that joins the domain, shares EFS
  over SMB and clones four repositories into it as sample data.
- **`03-datasync/`**: the bucket, the IAM role, the log group and Way 1.
- **`04-agent/`**: the agent and Way 2.

## The pieces of DataSync

- A **location** is one end of a copy: an EFS folder, an SMB share, an S3
  prefix. It holds the address and the way to sign in.
- A **task** joins a source and a destination, and holds the options.
- An **execution** is one run of a task, with its own counts, logs and report.
- An **agent** is an AWS appliance that mounts storage DataSync cannot reach
  and sends the data over HTTPS. Activating it is one web request to its port
  80, which returns a key. Terraform's `aws_datasync_agent` does this by
  itself.

Both tasks use the same options, written out in full:

| Option | Value | What it does |
|---|---|---|
| `transfer_mode` | `CHANGED` | skips what S3 already has |
| `verify_mode` | `ONLY_FILES_TRANSFERRED` | compares checksums for the files it copied |
| `preserve_deleted_files` | `REMOVE` | a file deleted at the source is deleted in S3 |
| `excludes` | `*/.git` | leaves out every `.git` folder, about half of the files here |
| `schedule` | `rate(1 hour)`, `DISABLED` | hourly is the fastest allowed; off so it cannot interrupt `validate.sh` |
| `task_report_config` | `STANDARD` | a JSON list of every file copied, skipped, verified and deleted |

`POINT_IN_TIME_CONSISTENT` would compare the whole source and destination
after every run. That costs a full scan each time, and AWS recommends the
option used here.

## Verified is not identical

`demo/report.txt` belongs to `jsmith` and has mode `0640`. After both
tasks report success:

| | At the source | S3, through EFS | S3, through SMB |
|---|---|---|---|
| **Contents** | | same checksum | same checksum |
| **Modified time** | | kept | kept |
| **Owner, group** | `10001:10001` | `10001:10001` | `65534:65534` |
| **Mode** | `0640` | `0640` | `0644` |
| **Windows owner and ACL** | shown over SMB | not stored | not stored |

- **What was lost.** For SMB to S3, DataSync writes default values, and
  [its docs](https://docs.aws.amazon.com/datasync/latest/userguide/metadata-copied.html)
  say Windows metadata such as ACLs is not preserved. Every file gets `0644`,
  so scripts lose their execute bit, and a private file is marked readable by
  everyone. No option changes this: DataSync refuses a task from SMB to S3
  that asks to keep owners, modes or ACLs.
- **Why it still says verified.** The SMB task's report on this file compares
  the size, the times and the checksum. It has no owner or mode in it, so
  there was nothing to fail on.
- **The metadata is only a label.** S3 does not enforce it. DataSync uses it
  when it copies the objects back to a file system.
- **The ACL here is Samba's view of the file's mode**, because EFS does not
  store Windows ACLs. A real Windows server's ACLs are lost in the same way.

## What the syncs show

| Between two syncs | EFS copies | SMB copies | Why |
|---|---|---|---|
| Nothing changes | 0 | 0 | everything is skipped |
| One file added, one deleted | 2, deletes 1 | 2, deletes 1 | the folder's modified time changed, and folders are objects too |
| One file edited, one `chmod` | 2 | 1 | an SMB client sees no mode, so `chmod` is not a change |

- **Versioning is the undo.** An edit adds a version, and a deletion adds a
  delete marker over the old version. Without versioning, `REMOVE` would
  delete the only copy in S3.
- **A `chmod` is a full copy.** S3 cannot change metadata in place, so Way 1
  writes the whole object again as a new version.

- **The agent copies only what its account can read.** Give a file mode
  `0600` and an owner other than `svc-datasync`: Way 1 copies it, because
  DataSync reads EFS as root. Way 2 skips it, logs `Permission denied`, and
  the whole run ends as `ERROR`, although every other file arrived.

## Prerequisites

* [An AWS Account](https://aws.amazon.com/console/)
* [Install AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
* [Install Terraform](https://developer.hashicorp.com/terraform/install)
* [Install jq](https://jqlang.github.io/jq/download/), `curl` and `git`

If this is your first time watching our content, we recommend starting with
this video: [AWS + Terraform: Easy Setup](https://youtu.be/BCMQo0CB9wk).

## Deploy

```bash
git clone https://github.com/mamonaco1973/aws-datasync.git
cd aws-datasync
./apply.sh
```

The build takes about 11 minutes and `validate.sh` about 10 more, most of it
DataSync starting tasks. A rerun of `apply.sh` changes nothing, then validates again.

```
#   Check                 Result
1   Agent                 one agent, ONLINE                                  PASS
2   Way 1 (EFS): copy     SUCCESS, 131 transferred, 131 verified             PASS
3   Way 2 (SMB): copy     SUCCESS, 131 transferred, 131 verified             PASS
4   Same objects          source 131, efs/ 131, smb/ 131                     PASS
5   .git filtered out     112 files at the source, 0 in S3                   PASS
6   Nothing changed       EFS copied 0, SMB copied 0                         PASS
7   One file added        EFS 2, SMB 2 (the file and its folder)             PASS
8   One file deleted      EFS 1, SMB 1; old version still in S3              PASS
9   Edit = new version    change-me.txt: efs/ 2, smb/ 2 versions             PASS
10  chmod is a change?    EFS copied 2, SMB 1: it saw only the edit          PASS
11  Way 1 metadata        owner 10001:10001, mode 100640: kept               PASS
12  Way 2 metadata        owner 65534:65534, mode 100644: lost               PASS
13  Modified time         the same on both ways                              PASS
14  Verified, not equal   Way 2: SUCCESS, same checksum, no mode compared    PASS
15  Schedule              rate(1 hour) DISABLED                              PASS
16  Logs                  /datasync/lab, 8 streams, one per run              PASS
...
All 16 checks passed
```

## Cost

About **$0.47 an hour** in `us-east-1` while it is up:

| | Per hour |
|---|---|
| Agent, `t3.2xlarge` | $0.333 |
| NAT gateway | $0.045 |
| Gateway, `t3.medium` | $0.042 |
| Domain controller, `t3.small` | $0.021 |
| Three public IPv4 addresses | $0.015 |
| Disks and secrets | about $0.014 |

DataSync itself charges $0.0125 per GB copied, which is under a cent here.
AWS asks for at least a `2xlarge` for the agent, and `t3` is the cheapest
family of that size used here.

## Try it

Start either way by hand, then watch its log:

```bash
aws datasync start-task-execution \
  --task-arn $(terraform -chdir=03-datasync output -raw task_arn)
aws logs tail /datasync/lab --follow
```

Use `04-agent` for Way 2. To change files on the source, open a session on
`datasync-gateway` with SSM and work in `/efs/projects`.

## Teardown

```bash
./destroy.sh
```

It stops any running execution, destroys the four phases in reverse and
empties the bucket. Then it asks AWS, not Terraform, whether any task, agent,
location, instance, disk, file system, bucket, secret, parameter, log group or
role is left, and fails if so.

## Notes

- **Nothing is open to the internet** except the agent's port 80, and that
  only to the machine that runs Terraform. SMB and NFS are open inside the VPC.
- **The SMB password is in the Terraform state** of `04-agent`, which stays
  on your machine and is ignored by Git.
- **The agent signs in with NTLMv2.** It is not in the domain, so the gateway
  sets `ntlm auth = ntlmv2-only` and runs `net ads join` after `realm join`.
  Without the second join, NTLMv2 sign-ins can fail while Kerberos ones work.
- **EFS is mounted by address.** A lookup made before its name exists is
  remembered as "not found" by the domain controller for 15 minutes.
