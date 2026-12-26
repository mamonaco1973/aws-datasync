#!/bin/bash
# ==============================================================================
# Gateway first boot: mount EFS, join the domain, share over SMB, load data
#
# Terraform renders this file, so shell braces are written $${like_this}.
# The log stays root-only at /root/userdata.log.
# ==============================================================================

set -euo pipefail

LOG=/root/userdata.log
touch "$LOG"
chmod 600 "$LOG"
exec >>"$LOG" 2>&1

# apply.sh waits for this. The instance ID tells it apart from a report left
# by an earlier server.
report() {
  aws ssm put-parameter --region us-east-1 --name "${ready_param}" \
    --value "$1 $(cloud-init query instance_id)" --type String --overwrite
}
trap 'echo "ERROR: line $LINENO: $BASH_COMMAND"; report failed || true' ERR

export DEBIAN_FRONTEND=noninteractive

# Mirrors and the snap store can time out in the first seconds after boot.
retry() {
  for _ in 1 2 3 4 5; do
    "$@" && return 0
    sleep 15
  done
  return 1
}

# ------------------------------------------------------------------------------
# Packages
# ------------------------------------------------------------------------------
retry apt-get update -y
retry apt-get install -y \
  realmd sssd-ad sssd-tools libnss-sss libpam-sss adcli krb5-user packagekit \
  samba samba-common-bin samba-libs smbclient \
  winbind libpam-winbind libnss-winbind \
  nfs-common stunnel4 dnsutils git jq
retry snap install aws-cli --classic
export PATH="$PATH:/snap/bin"

# ------------------------------------------------------------------------------
# EFS, encrypted in transit
# ------------------------------------------------------------------------------
retry git clone -q --depth 1 \
  https://github.com/mamonaco1973/amazon-efs-utils.git /tmp/efs-utils
dpkg -i /tmp/efs-utils/amazon-efs-utils*.deb

# By address, not name: a lookup made before the name exists is remembered
# as "not found" by the domain controller for 15 minutes.
mkdir -p /efs
echo "${efs_id}:/ /efs efs _netdev,tls,mounttargetip=${efs_ip} 0 0" >> /etc/fstab
systemctl daemon-reload
retry mount /efs

# ------------------------------------------------------------------------------
# Domain join
# ------------------------------------------------------------------------------
secret=$(retry aws secretsmanager get-secret-value --region us-east-1 \
  --secret-id "${admin_secret}" --query SecretString --output text)
admin_password=$(jq -r .password <<<"$secret")
admin_username=$(jq -r .username <<<"$secret" | sed 's/.*\\//')

echo "$admin_password" | realm join --membership-software=samba \
  -U "$admin_username" "${domain_fqdn}"

# Use the UIDs and GIDs stored in AD, so names, files and S3 metadata agree.
sed -i -e 's/use_fully_qualified_names = True/use_fully_qualified_names = False/' \
  -e 's/ldap_id_mapping = True/ldap_id_mapping = False/' /etc/sssd/sssd.conf

# Renaming the server after the join would orphan its machine account.
machine_name=$(testparm -s --parameter-name='netbios name' 2>/dev/null)
systemctl stop sssd

# ------------------------------------------------------------------------------
# Samba
# ------------------------------------------------------------------------------
cat > /etc/samba/smb.conf <<EOF
[global]
workgroup = ${netbios}
realm = ${realm}
netbios name = $${machine_name}
security = ads
kerberos method = secrets and keytab

# The DataSync agent is not in the domain, so it has no Kerberos ticket
# and signs in with NTLMv2.
ntlm auth = ntlmv2-only

# Keyed by the workgroup: Samba ignores an idmap section named after the
# realm, and AD users then get the wrong UIDs.
idmap config ${netbios} : backend = sss
idmap config ${netbios} : range = 10000-1999999999
idmap config * : backend = tdb
idmap config * : range = 1-9999
min domain uid = 0
winbind use default domain = yes

load printers = no
printing = bsd
printcap name = /dev/null
disable spoolss = yes

[projects]
path = /efs/projects
read only = no
guest ok = no
create mask = 0664
directory mask = 0775
force group = ${force_group}
EOF

sed -i -e 's/^\(passwd:\|group:\).*/\1 files sss winbind/' /etc/nsswitch.conf

mkdir -p /efs/projects
testparm -s >/dev/null
systemctl restart winbind smbd nmbd sssd

# realm join can leave winbind's machine trust broken. Kerberos clients hide
# that; NTLMv2 ones, such as the agent, fail to sign in.
net ads join -U "$admin_username%$admin_password"
systemctl restart winbind smbd
retry wbinfo -t

# ------------------------------------------------------------------------------
# Sample data
# ------------------------------------------------------------------------------
retry id jsmith
chgrp "${force_group}" /efs/projects
chmod 2775 /efs/projects
cd /efs/projects

for repo in aws-efs aws-mgn-example aws-workspaces aws-mysql; do
  retry git clone -q "https://github.com/mamonaco1973/$repo.git"
done

# A file with an owner and a mode worth keeping: did they reach S3?
mkdir -p demo
echo "Quarterly numbers. Owner jsmith, group ${force_group}, mode 0640." \
  > demo/report.txt
chown jsmith:"${force_group}" demo/report.txt
chmod 0640 demo/report.txt

# ------------------------------------------------------------------------------
# Ready
#
# Last, because a DataSync task started any earlier would copy half the data.
# ------------------------------------------------------------------------------
retry report ready
echo "Done: $(date -Is)"
