# Module "topic": an SNS topic that delivers every message into one SQS queue.

resource "aws_sns_topic" "this" {
  name = var.name
}

resource "aws_sns_topic_subscription" "queue" {
  topic_arn = aws_sns_topic.this.arn
  protocol  = "sqs"
  endpoint  = var.queue_arn
}

# On AWS, a queue only accepts messages from SNS if its policy allows that topic to send.
data "aws_iam_policy_document" "allow_topic" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [var.queue_arn]
    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_sns_topic.this.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "allow_topic" {
  queue_url = var.queue_url
  policy    = data.aws_iam_policy_document.allow_topic.json
}
