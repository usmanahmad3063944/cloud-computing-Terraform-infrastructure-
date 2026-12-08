# main.tf: the same kind of resource in two regions.

# Uses the default provider -> us-east-1
resource "aws_sqs_queue" "east" {
  name = "tf-lab05-jobs"
  tags = { Lab = "05-providers" }
}

# Uses the aliased provider -> us-west-2
resource "aws_sqs_queue" "west" {
  provider = aws.west

  name = "tf-lab05-jobs" # same name is fine: regions are separate
  tags = { Lab = "05-providers" }
}

# Data sources can use an alias too.
data "aws_region" "east" {}

data "aws_region" "west" {
  provider = aws.west
}
