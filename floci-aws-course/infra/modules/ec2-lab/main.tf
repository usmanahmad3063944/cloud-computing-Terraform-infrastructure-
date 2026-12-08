# EC2 lab module: one Amazon Linux 2023 instance to learn the EC2 basics
# (AMI, instance type, user data, tags, instance profile, SSM Run Command) and OUTBOUND (egress)
# security-group rules. The todo app itself runs on ECS.
# Floci 2.5.0 notes:
#   - Egress rules on the instance's own security group are enforced like on AWS.
#   - Ingress rules on OTHER groups do not match traffic coming from an instance (Floci sees the
#     instance's internal Docker address), so "sg-db allows sg-lab" works on AWS but not here.
#   - The instance metadata service (IMDS) is not available, so the instance profile is not used on Floci.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "vpc_id" {
  description = "VPC of the lab security group"
  type        = string
}

variable "subnet_id" {
  description = "Private subnet for the instance (app-a)"
  type        = string
}

variable "db_security_group_id" {
  description = "Security group of the database task (sg-db), used by the 'both sides must allow' exercise"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "allow_http_out" {
  description = "Exercise 1: allow the instance to open HTTP (port 80) connections to the internet"
  type        = bool
  default     = false
}

variable "allow_db_out" {
  description = "Exercise 2: allow the instance to open Postgres (5432) connections to the database tasks"
  type        = bool
  default     = false
}

variable "db_allows_lab" {
  description = "Exercise 2 (AWS only): let sg-db accept 5432 from the lab instance. Floci 2.5.0 does not apply it."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------- AMI
# The AWS way to find the newest Amazon Linux 2023 image: AWS publishes its ID in a public SSM parameter.
# No hard-coded AMI ID, so the code keeps working when AWS releases a new image.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ---------------------------------------------------------------- instance role (instance profile)
# The SSM agent on the instance uses this role to talk to Systems Manager (Run Command, Session Manager).
# An "instance profile" is the container that attaches a role to an EC2 instance.
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lab" {
  name               = "${var.name}-ec2-lab"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
  tags               = { Name = "${var.name}-ec2-lab" }
}

# AWS managed policy with exactly what the SSM agent needs.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.lab.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "lab" {
  name = "${var.name}-ec2-lab"
  role = aws_iam_role.lab.name
}

# ---------------------------------------------------------------- security group
# No inbound rules at all: nobody needs to connect TO this instance. We manage it with SSM Run Command,
# which the agent fetches over an OUTBOUND connection. So no SSH port is open.
resource "aws_security_group" "lab" {
  name        = "${var.name}-sg-lab"
  description = "EC2 lab instance: no inbound, outbound rules set per exercise"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg-lab", Tier = "lab" }
}

# Always on: HTTPS out. On AWS the SSM agent must reach the Systems Manager endpoints over 443,
# otherwise Run Command cannot reach the instance. (Floci delivers commands without it.)
resource "aws_vpc_security_group_egress_rule" "https_out" {
  security_group_id = aws_security_group.lab.id
  description       = "HTTPS out (SSM agent, package downloads)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

# Exercise 1: HTTP out to the internet.
resource "aws_vpc_security_group_egress_rule" "http_out" {
  count = var.allow_http_out ? 1 : 0

  security_group_id = aws_security_group.lab.id
  description       = "HTTP out (exercise 1)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

# Exercise 2: Postgres out, ONLY to tasks that have sg-db (not to the whole internet).
resource "aws_vpc_security_group_egress_rule" "db_out" {
  count = var.allow_db_out ? 1 : 0

  security_group_id            = aws_security_group.lab.id
  description                  = "Postgres out to the database (exercise 2)"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = var.db_security_group_id
}

# Exercise 2, the other side: the database must also ACCEPT the connection.
# On AWS this rule makes the connection work. Floci 2.5.0 does not match it for EC2 traffic (see top).
resource "aws_vpc_security_group_ingress_rule" "db_from_lab" {
  count = var.db_allows_lab ? 1 : 0

  security_group_id            = var.db_security_group_id
  description                  = "Postgres from the EC2 lab instance (exercise 2)"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.lab.id
}

# ---------------------------------------------------------------- instance
resource "aws_instance" "lab" {
  ami                         = data.aws_ssm_parameter.al2023.insecure_value
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [aws_security_group.lab.id]
  iam_instance_profile        = aws_iam_instance_profile.lab.name
  associate_public_ip_address = false # private subnet: not reachable from the internet

  # Require IMDSv2 (session tokens) for the metadata service: the current AWS security recommendation.
  metadata_options {
    http_tokens = "required"
  }

  # User data: a script that runs once, as root, on the first boot. Here it only writes a file,
  # so you can check with Run Command that it ran.
  user_data                   = <<-EOT
    #!/bin/bash
    mkdir -p /opt/todo-lab
    echo "Hello from the ${var.name} EC2 lab. User data ran at $(date -u)." > /opt/todo-lab/hello.txt
  EOT
  user_data_replace_on_change = true # a changed script only runs on a NEW instance, so replace it

  tags = {
    Name = "${var.name}-ec2-lab"
    Lab  = "chapter-24"
  }
}

# ---------------------------------------------------------------- outputs
output "instance_id" {
  description = "ID of the lab instance (used with aws ssm send-command)"
  value       = aws_instance.lab.id
}

output "private_ip" {
  description = "Private IP address AWS assigned to the instance"
  value       = aws_instance.lab.private_ip
}

output "ami_id" {
  description = "AMI the instance was started from"
  value       = aws_instance.lab.ami
}

output "security_group_id" {
  description = "ID of todo-sg-lab"
  value       = aws_security_group.lab.id
}
