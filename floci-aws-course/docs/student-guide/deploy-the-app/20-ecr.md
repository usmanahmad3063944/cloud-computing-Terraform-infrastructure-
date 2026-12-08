# Chapter 20: The image registry

Your folder: `labs/todo-app` → new module `modules/registry`

## About this lab

**Purpose:** ECS runs containers from **images**, and on AWS those images come from a private registry in your own account: **ECR**. Here you create one repository per app image, then put the todo app's two images in them, so chapters 21–23 can run them.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **ECR** | **Elastic Container Registry** | AWS's private Docker registry. One **repository** per image name; each image version has a **tag** (`1.0.0`). | `todo-backend` and `todo-frontend`. |
| **Image tag** | | A name for one version of an image. | `1.0.0`. |
| **Immutable tags** | | Once `1.0.0` is pushed, it can never point to different contents. A deploy of `1.0.0` always runs the same code. | Both repositories. |
| **Lifecycle policy** | | Rules that delete old images automatically (storage costs money). | Keep the 10 newest. |
| **GHCR** | **GitHub Container Registry** | GitHub's public registry (`ghcr.io`). | Where your instructor publishes the app's images. |

**What you build:** 2 repositories with lifecycle policies (4 resources), then 2 images pushed into them.

**What you'll be able to do by the end:**

- Create ECR repositories with Terraform, with immutable tags and a lifecycle policy.
- Log Docker in to ECR and push an image (`docker tag`, `docker push`).
- Explain why production deploys use a fixed tag, never `latest`.
- Use a `set` with `for_each`, and chain `for_each` from one resource to another.

## 20.1 How an image gets to ECS

```
GHCR (public)  ──docker pull──▶  your laptop  ──docker tag + push──▶  ECR (private, your account)  ──pull──▶  ECS task
                          or: docker build from app\ ──┘
```

Why copy into ECR at all, when GHCR is public? On AWS, pulling from your own ECR is faster, works from private subnets without internet access, is controlled by IAM (the task execution role, chapter 18), and keeps working if GHCR has an outage.

## 20.2 The module

```powershell
New-Item -ItemType Directory ..\..\modules\registry -Force | Out-Null
```

**New file** `modules/registry/main.tf`:

```hcl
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
```

- `for_each` over a **set** of strings: `each.key` and `each.value` are both the name.
- `for_each = aws_ecr_repository.this` **chains** two resources: one lifecycle policy per repository, with `each.value` being the whole repository object.

**Add to** `envs/local/variables.tf`:

```hcl
variable "ecr_keep_images" {
  description = "How many newest images each ECR repository keeps"
  type        = number
  default     = 10
}
```

**Add to** `envs/local/main.tf`:

```hcl
# Chapter 20: private ECR repositories for the app images.
module "registry" {
  source = "../../modules/registry"

  repositories = ["${var.name}-frontend", "${var.name}-backend"]
  keep_images  = var.ecr_keep_images
  # Classroom setting: let `terraform destroy` remove repositories that still hold images (chapter 25).
  force_delete = true
}
```

**Add to** `envs/local/outputs.tf`:

```hcl
output "ecr_repository_urls" {
  description = "ECR repository URL by name (push images here; task definitions pull from here)"
  value       = module.registry.repository_urls
}
```

## 20.3 Run it

```powershell
terraform init
terraform apply
```

```
  # module.registry.aws_ecr_lifecycle_policy.this["todo-backend"] will be created
  # module.registry.aws_ecr_lifecycle_policy.this["todo-frontend"] will be created
  # module.registry.aws_ecr_repository.this["todo-backend"] will be created
  # module.registry.aws_ecr_repository.this["todo-frontend"] will be created
...
Apply complete! Resources: 4 added, 0 changed, 0 destroyed.

Outputs:
...
ecr_repository_urls = {
  "todo-backend" = "localhost:4566/000000000000/us-east-1/todo-backend"
  "todo-frontend" = "localhost:4566/000000000000/us-east-1/todo-frontend"
}
```

**UI:** **ECR**: both repositories, with **IMMUTABLE** tags and Scan on Push **Yes**.

**Floci note:** on AWS the URL looks like `000000000000.dkr.ecr.us-east-1.amazonaws.com/todo-backend`. The course runs Floci with path-style ECR addresses (`FLOCI_SERVICES_ECR_URI_STYLE: path`), because Windows can't resolve the other style. Your code never types the URL: it uses the output.

## 20.4 Get the images

You need two images on your laptop: `todo-backend:1.0.0` and `todo-frontend:1.0.0`. **Use way A.** Use way B only if your instructor tells you to, or if GHCR can't be reached.

**A. Pull the published images from GHCR.** The course publishes them there (public, no login needed):

```powershell
docker pull ghcr.io/saadirfan41/todo-backend:1.0.0
docker pull ghcr.io/saadirfan41/todo-frontend:1.0.0
docker tag ghcr.io/saadirfan41/todo-backend:1.0.0 todo-backend:1.0.0
docker tag ghcr.io/saadirfan41/todo-frontend:1.0.0 todo-frontend:1.0.0
```

**B. Build them from the code in `app\`.** Run from the repository root. It takes a few minutes the first time:

```powershell
docker build --provenance=false --sbom=false -t todo-backend:1.0.0 app\backend
docker build --provenance=false --sbom=false -t todo-frontend:1.0.0 app\frontend
```

`--provenance=false --sbom=false` stops Docker from adding extra attestation entries to the image, so ECR holds one plain image per tag. Every line of the two `Dockerfile`s is commented, if you want to see how the images are made. You don't change them.

Either way, check:

```powershell
docker images "todo-*"
```

```
IMAGE                 ID             DISK USAGE   CONTENT SIZE   EXTRA
todo-backend:1.0.0    195e83e84b3d        369MB         90.9MB
todo-frontend:1.0.0   a8be706354d2       99.1MB         29.5MB
```

## 20.5 Push them to ECR

Back in `labs\todo-app\envs\local`:

```powershell
$repos = terraform output -json ecr_repository_urls | ConvertFrom-Json
aws ecr get-login-password | docker login --username AWS --password-stdin localhost:4566
```

```
Login Succeeded
```

`get-login-password` gets a temporary password from ECR (valid 12 hours) and hands it to `docker login` through the pipe (`|`), so it never appears on screen or in your history.

Tag each image with its ECR address, then push:

```powershell
docker tag todo-backend:1.0.0 "$($repos.'todo-backend'):1.0.0"
docker push "$($repos.'todo-backend'):1.0.0"
docker tag todo-frontend:1.0.0 "$($repos.'todo-frontend'):1.0.0"
docker push "$($repos.'todo-frontend'):1.0.0"
```

```
The push refers to repository [localhost:4566/000000000000/us-east-1/todo-backend]
4289ee8df414: Pushed
80b9c2d0e69f: Pushed
...
1.0.0: digest: sha256:195e83e84b3dd8cf41138df398c7cb675ad0bcca50b95f14caeaaf413bf71235 size: 2191
The push refers to repository [localhost:4566/000000000000/us-east-1/todo-frontend]
a13b50162360: Pushed
...
1.0.0: digest: sha256:a8be706354d27c0a94896eb3e5675409ea13def4a78d781f5035f15460ff23ce size: 2570
```

A Docker image is just a name pointing at layers. `docker tag` gives the same image a second name, its address in ECR, and `docker push` uploads it there. (`$repos.'todo-backend'` needs quotes because the name contains a `-`.)

Your image IDs will differ. The `digest` (`sha256:...`) is a fingerprint of the image's contents: the same contents always give the same digest.

**Check it:**

```powershell
aws ecr describe-images --repository-name todo-backend --query "imageDetails[].[imageTags[0],imageDigest,imageSizeInBytes]" --output table
```

```
--------------------------------------------------------------------------------------------------
|                                         DescribeImages                                         |
+-------+----------------------------------------------------------------------------+-----------+
|  1.0.0|  sha256:195e83e84b3dd8cf41138df398c7cb675ad0bcca50b95f14caeaaf413bf71235   |  90927040 |
+-------+----------------------------------------------------------------------------+-----------+
```

**UI:** **ECR** → `todo-backend` → **JSON** tab: the image, its digest and size. (The UI shows images only in the JSON tab.)

## 20.6 Try it: immutable tags

Push a **different** image under the existing tag `1.0.0`. The frontend image will do:

```powershell
docker tag todo-frontend:1.0.0 "$($repos.'todo-backend'):1.0.0"
docker push "$($repos.'todo-backend'):1.0.0"
```

```
The push refers to repository [localhost:4566/000000000000/us-east-1/todo-backend]
a13b50162360: Mounted from 000000000000/us-east-1/todo-frontend
...
error from registry: The image tag 1.0.0 already exists in the todo-backend repository and cannot be overwritten because the tag is immutable.
```

Refused: `1.0.0` will always mean the same backend. Put the right image back under that local name, so later commands don't use the wrong one:

```powershell
docker tag todo-backend:1.0.0 "$($repos.'todo-backend'):1.0.0"
```

**Floci notes:** Floci doesn't scan images, doesn't delete old images with the lifecycle policy, and accepts any `docker login` password. On AWS all three work. Teach yourself the rules here; they matter on AWS.

## 20.7 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `denied` or `not found` from `ghcr.io` | The image name or tag is mistyped, or the images aren't public yet | Check the commands in 20.4 way A; or use way B |
| `no basic auth credentials` on push | You skipped `docker login` | Run the login line again |
| `tag invalid: The image tag '1.0.0' already exists` | Immutable tags (section 20.6) | Push new code under a new tag, e.g. `1.0.1` |
| `only the available single-platform image was pushed` | The image has several platforms, and Docker pushes the one you have | Expected; nothing to fix |
| `$repos` is empty | You ran the line outside `envs\local` | `cd labs\todo-app\envs\local` first |

Next: [Chapter 21: The database on ECS](21-database.md).
