# data.tf: DATA sources READ information that already exists. Terraform never creates,
# changes or deletes anything through a data block.

# Who am I? (account ID, ARN of the caller)
data "aws_caller_identity" "current" {}

# Which region is the provider using?
data "aws_region" "current" {}

# Which Availability Zones exist in this region?
data "aws_availability_zones" "available" {
  state = "available"
}

# The default VPC that every AWS region (and Floci) has.
data "aws_vpc" "default" {
  default = true
}

# All subnets of that VPC.
data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# The newest Amazon Linux 2023 AMI, from the public parameter AWS publishes.
data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# A bucket made OUTSIDE Terraform (with the AWS CLI, see the chapter). Terraform only reads it.
data "aws_s3_bucket" "made_by_cli" {
  bucket = "tf-lab04-made-by-cli"
}

# Some data sources call no API at all: this one just builds a JSON policy document.
data "aws_iam_policy_document" "ec2_can_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}
