# main.tf: RESOURCE blocks. Terraform creates, updates and deletes these to match the code.
# Many arguments below come from the data sources in data.tf.

# A security group in the default VPC. UI: Networking -> Security Groups
resource "aws_security_group" "web" {
  name        = "tf-lab04-web"
  description = "HTTPS from inside the default VPC"
  vpc_id      = data.aws_vpc.default.id # <- from a data source
  tags        = { Lab = "04-resource-and-data" }
}

resource "aws_vpc_security_group_ingress_rule" "https_from_vpc" {
  security_group_id = aws_security_group.web.id # <- from another resource
  description       = "HTTPS from the VPC"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = data.aws_vpc.default.cidr_block # 172.31.0.0/16
}

# An IAM role whose trust policy was built by a data source. UI: Identity -> Roles
resource "aws_iam_role" "reader" {
  name               = "tf-lab04-reader"
  assume_role_policy = data.aws_iam_policy_document.ec2_can_assume.json
  tags               = { Lab = "04-resource-and-data" }
}

# A file written INTO the bucket that the CLI created. Terraform manages the file, not the bucket.
# UI: Storage -> tf-lab04-made-by-cli
resource "aws_s3_object" "report" {
  bucket       = data.aws_s3_bucket.made_by_cli.id
  key          = "written-by-terraform.txt"
  content_type = "text/plain"
  content      = <<-EOT
    Account: ${data.aws_caller_identity.current.account_id}
    Region:  ${data.aws_region.current.region}
    Zones:   ${join(", ", data.aws_availability_zones.available.names)}
    AMI:     ${nonsensitive(data.aws_ssm_parameter.al2023_ami.insecure_value)}
  EOT
}

# ---------------------------------------------------------------- advanced: meta-arguments
# for_each: one resource block -> one resource PER item. UI: Parameter Store (3 parameters)
resource "aws_ssm_parameter" "feature" {
  for_each = toset(["search", "dark-mode", "export"])

  name  = "/tf-lab04/features/${each.key}"
  type  = "String"
  value = "enabled"
  tags  = { Lab = "04-resource-and-data" }
}

# count: N copies, numbered 0, 1, ... UI: SQS (2 queues)
resource "aws_sqs_queue" "worker" {
  count = 2

  name = "tf-lab04-worker-${count.index}"
  tags = { Lab = "04-resource-and-data" }
}

# depends_on: an EXTRA ordering rule, for dependencies Terraform cannot see in the references.
resource "aws_ssm_parameter" "role_ready" {
  name  = "/tf-lab04/role-ready"
  type  = "String"
  value = "created after the role"
  tags  = { Lab = "04-resource-and-data" }

  depends_on = [aws_iam_role.reader]
}

# lifecycle: change HOW Terraform handles a resource.
resource "aws_ssm_parameter" "tuned_by_hand" {
  name  = "/tf-lab04/tuned-by-hand"
  type  = "String"
  value = "initial value from Terraform"
  tags  = { Lab = "04-resource-and-data" }

  lifecycle {
    # Someone may change the value by hand later. Terraform should NOT change it back.
    ignore_changes = [value]
  }
}
