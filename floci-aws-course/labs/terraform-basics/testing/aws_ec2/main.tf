# To create an ec2 instance we need a few things in which our ec2 instance will run
# 1: Login Keys (ssh-keygen)

resource "aws_key_pair" "aws_public_key" {
  key_name   = "aws_public_key"
  public_key = file("${path.module}/ec2_key_pair.pub") # verify filename matches your .pub file
}

# 2: VPC

resource "aws_default_vpc" "default" {
  tags = {
    Name = "Default VPC"
  }
}

# 3: Security group

resource "aws_security_group" "ec2_security_group" {
  name        = "automate-sg"
  description = "this will add a TF generated Security group"
  vpc_id      = aws_default_vpc.default.id # resource attribute reference.

  tags = {
    Name = "automate-sg"
  }
}

# 4a: Inbound rules
resource "aws_vpc_security_group_ingress_rule" "ssh_open" {
  security_group_id = aws_security_group.ec2_security_group.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH open"
}

resource "aws_vpc_security_group_ingress_rule" "http_open" {
  security_group_id = aws_security_group.ec2_security_group.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  description       = "HTTP open"
}

resource "aws_vpc_security_group_ingress_rule" "fastapi_app" {
  security_group_id = aws_security_group.ec2_security_group.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 8000
  to_port           = 8000
  description       = "FastApi app"
}

# 4b: Outbound rules
resource "aws_vpc_security_group_egress_rule" "all_access_outbound" {
  security_group_id = aws_security_group.ec2_security_group.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "all access open outbound"
}

# 5: EC2 Instance

data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_instance" "my_instance" {
  key_name        = aws_key_pair.aws_public_key.key_name
  security_groups = [aws_security_group.ec2_security_group.id]
  instance_type   = "t2.micro"
  ami             = data.aws_ssm_parameter.ubuntu.insecure_value

  root_block_device {
    volume_size = 15
    volume_type = "gp3"
  }

  tags = {
    Name = "my-local-ec2-instance"
  }
}

# 6: EC2 Public IP

output "ec2_public_ip" {
  value = aws_instance.my_instance.public_ip
}
# ssh -i .\ec2_key_pair ubuntu@<PUBLIC_IP>
