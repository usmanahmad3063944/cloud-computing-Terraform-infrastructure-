# Registry module: the private ECR repositories that hold the app images.
# On AWS, ECS pulls images from a private registry in the same account, and IAM decides who may
# push and pull. The task definitions (chapters 21-23) use the repository_url output directly.

variable "repositories" {
  description = "Names of the ECR repositories to create"
  type        = set(string)
}

variable "keep_images" {
  description = "Lifecycle rule: keep only this many newest images per repository; older ones are expired"
  type        = number
  default     = 10
  validation {
    condition     = var.keep_images >= 1
    error_message = "keep_images must be at least 1."
  }
}

variable "force_delete" {
  description = "Let `terraform destroy` delete a repository that still holds images. True for a classroom, false in production."
  type        = bool
  default     = false
}

resource "aws_ecr_repository" "this" {
  # One repository per name, e.g. todo-frontend and todo-backend.
  for_each = var.repositories

  name         = each.key
  force_delete = var.force_delete

  # IMMUTABLE: once a tag (e.g. 1.0.0) is pushed, it can never point to a different image.
  # A deploy that says "1.0.0" always runs exactly the same code. New code needs a new tag.
  image_tag_mutability = "IMMUTABLE"

  # On AWS this scans each pushed image for known vulnerabilities.
  # Floci stores the setting but does not scan.
  image_scanning_configuration {
    scan_on_push = true
  }

  tags = { Name = each.key }
}

# Expire old images automatically so the registry does not grow forever (storage costs money on AWS).
# Floci 2.5.0 stores this policy, but doesn't delete images with it.
resource "aws_ecr_lifecycle_policy" "this" {
  for_each   = aws_ecr_repository.this
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep only the ${var.keep_images} newest images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = var.keep_images
      }
      action = { type = "expire" }
    }]
  })
}

output "repository_urls" {
  description = "Repository URL by name. Use it as the image address in task definitions: <url>:<tag>"
  value       = { for name, repo in aws_ecr_repository.this : name => repo.repository_url }
}
