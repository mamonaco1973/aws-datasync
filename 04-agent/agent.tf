# ==============================================================================
# The agent: AWS's own appliance on EC2
#
# It mounts the share and sends the data to DataSync over HTTPS. AWS asks for
# at least a 2xlarge; t3 is the cheapest family of that size.
#
# Activation is one web request to port 80, sent from the machine that runs
# Terraform, which returns a key that ties the agent to this account. So the
# agent needs an address that machine can reach, and port 80 is open to that
# machine only.
# ==============================================================================

locals {
  dir = data.terraform_remote_state.directory.outputs
  srv = data.terraform_remote_state.servers.outputs
  ds  = data.terraform_remote_state.datasync.outputs
}

data "aws_ssm_parameter" "agent_ami" {
  name = "/aws/service/datasync/ami"
}

data "http" "my_ip" {
  url = "https://checkip.amazonaws.com"
}

resource "aws_security_group" "agent" {
  name        = "datasync-agent-sg"
  description = "Activation from the build machine only"
  vpc_id      = local.dir.vpc_id
  tags        = { Name = "datasync-agent-sg" }

  ingress {
    description = "Activation"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [sensitive("${chomp(data.http.my_ip.response_body)}/32")]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "agent" {
  ami                         = data.aws_ssm_parameter.agent_ami.insecure_value
  instance_type               = "t3.2xlarge"
  subnet_id                   = local.dir.vm_subnet_id
  vpc_security_group_ids      = [aws_security_group.agent.id]
  associate_public_ip_address = true

  # A new agent image must not replace an activated agent on a rerun.
  lifecycle {
    ignore_changes = [ami]
  }

  # default_tags does not reach the disks.
  volume_tags = { Lab = "aws-datasync" }

  tags = { Name = "datasync-agent" }
}

# Fetches the key from port 80 and registers the agent.
resource "aws_datasync_agent" "agent" {
  name       = "datasync-agent"
  ip_address = aws_instance.agent.public_ip

  timeouts {
    create = "15m"
  }
}
