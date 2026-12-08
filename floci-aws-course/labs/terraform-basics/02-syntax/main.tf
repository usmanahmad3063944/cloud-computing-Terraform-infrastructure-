# Lab 02: Terraform (HCL) syntax. Every resource below shows one or more syntax features.
# Open the Floci UI pages named in the comments after `terraform apply`.

# ---------------------------------------------------------------------------
# Blocks, labels, arguments and the basic value types: string, number, bool.
# UI: SQS
# ---------------------------------------------------------------------------
resource "aws_sqs_queue" "orders" {              # block type "resource", two labels: resource type + local name
  name                       = "tf-lab02-orders" # string
  delay_seconds              = 0                 # number
  visibility_timeout_seconds = 30                # number
  message_retention_seconds  = 60 * 60 * 24      # arithmetic: 86400 seconds = 1 day
  fifo_queue                 = false             # bool

  tags = { # map: { key = value, ... }
    Lab     = "02-syntax"
    Feature = "types"
  }
}

// Comments: "#" and "//" comment out the rest of the line,
/* and slash-star ... star-slash
   comments out several lines. */

# ---------------------------------------------------------------------------
# String features: interpolation ${...}, functions, heredoc.
# UI: Parameter Store
# ---------------------------------------------------------------------------
resource "aws_ssm_parameter" "greeting" {
  name  = "/tf-lab02/greeting"
  type  = "String"
  value = "Hello from ${upper("terraform")}, queue ${aws_sqs_queue.orders.name}" # interpolation + function + reference

  # Heredoc: a multi-line string. "<<-" removes the indentation.
  description = <<-EOT
    Written by lab 02.
    Shows interpolation, functions and heredoc strings.
  EOT

  tags = { Lab = "02-syntax", Feature = "strings" }
}

# ---------------------------------------------------------------------------
# Collections: lists, for expressions, conditionals, jsonencode.
# UI: Parameter Store
# ---------------------------------------------------------------------------
resource "aws_ssm_parameter" "colors" {
  name  = "/tf-lab02/colors"
  type  = "StringList"
  value = join(",", ["red", "green", "blue"]) # list -> "red,green,blue"
  tags  = { Lab = "02-syntax", Feature = "lists" }
}

resource "aws_ssm_parameter" "loud_colors" {
  name  = "/tf-lab02/loud-colors"
  type  = "StringList"
  value = join(",", [for c in ["red", "green", "blue"] : upper(c)]) # for expression -> "RED,GREEN,BLUE"
  tags  = { Lab = "02-syntax", Feature = "for-expression" }
}

resource "aws_ssm_parameter" "settings" {
  name = "/tf-lab02/settings"
  type = "String"
  # jsonencode turns a Terraform object into a JSON string.
  value = jsonencode({
    retries = 3
    debug   = false
    regions = ["us-east-1", "us-west-2"]
  })
  tags = { Lab = "02-syntax", Feature = "jsonencode" }
}

resource "aws_ssm_parameter" "check" {
  name  = "/tf-lab02/check"
  type  = "String"
  value = length(["a", "b", "c"]) == 3 ? "three items" : "something else" # condition ? if_true : if_false
  tags  = { Lab = "02-syntax", Feature = "conditional" }
}

# ---------------------------------------------------------------------------
# Nested blocks: a block inside a block (no "=" sign). Some can repeat.
# UI: DynamoDB
# ---------------------------------------------------------------------------
resource "aws_dynamodb_table" "scores" {
  name         = "tf-lab02-scores"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "player"
  range_key    = "game"

  attribute { # nested block, used twice
    name = "player"
    type = "S" # S = string
  }

  attribute {
    name = "game"
    type = "S"
  }

  tags = { Lab = "02-syntax", Feature = "nested-blocks" }
}
