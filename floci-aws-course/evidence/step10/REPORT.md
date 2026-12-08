# Step 10: ECR, private image repositories

**Date:** 2026-11-27
**Status:** PASS with limitations, using **stand-in images** (instructor's choice: "ECR now, app later").
- Two repositories (`todo-frontend`, `todo-backend`) are built with Terraform.
- Login, push and pull all work. IMMUTABLE tags are proven both ways.
- An ECS task runs straight from the ECR address, even with no local copy of the image, and a missing tag fails to start.
- **Limits:**
  - The lifecycle policy is stored but never expires anything.
  - Scanning is not performed.
  - `docker login` accepts any password.
  - The UI doesn't show repository tags.
- **Still to do after Phase A:** pull the real images from GHCR and push them with their version tag. The stand-in tag `0.0.0-standin` stays in the repositories until then.

**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4, Docker Desktop engine 29.9.2

## Goal
Create private ECR repositories with Terraform and copy the app images into them. The task definitions in Steps 11–13 use `repository_url` directly.

## Why
- On AWS, ECS pulls images from a registry in the same account, and IAM controls who can push and pull.
- The tags are IMMUTABLE so that a tag such as `1.0.0` always means the same image. Rollbacks are safe, and a deploy can't silently change.
- A lifecycle rule keeps registry storage, which is billed on AWS, from growing forever.

## Docs checked (2026-11-27)
- Floci ECR: https://floci.io/floci/services/ecr/
  - `GetAuthorizationToken` returns `AWS:floci`. The backing `registry:2` "runs without auth, so any … docker login succeeds".
  - Path URI style: `localhost:<port>/<account>/<region>/<repo>`.
  - IMMUTABLE tags reject "every replacement".
  - `PutImageScanningConfiguration` is stored; "Image scanning (StartImageScan, DescribeImageScanFindings)" is listed as not implemented.
  - Lifecycle: "A background sweep applies every repository's policy every `FLOCI_SERVICES_ECR_LIFECYCLE_SWEEP_INTERVAL_SECONDS` (60 by default)". `lastEvaluatedAt` is the epoch until the sweep has run.
  - Repository policies are "stored, not enforced". Encryption configuration isn't mentioned.
  - With a Docker 29 containerd image store, use path style (`*.localhost` is treated as HTTPS).
- AWS provider 6.74.0: `aws_ecr_repository` (`image_tag_mutability`, `image_scanning_configuration`, `force_delete`) and `aws_ecr_lifecycle_policy`.
- Step 4 already showed that `FLOCI_SERVICES_ECR_URI_STYLE=path` is needed: the default hostname style failed inside tasks with "no such host".

## Files
| File | What it holds |
|---|---|
| `infra/modules/registry/main.tf` (new) | `aws_ecr_repository` per name (`for_each`): IMMUTABLE, `scan_on_push`, `force_delete` variable. `aws_ecr_lifecycle_policy`: keep the `keep_images` newest images (validated ≥ 1). Output `repository_urls` |
| `infra/envs/local/main.tf` | `module "registry"` with `["todo-frontend","todo-backend"]`, `keep_images = var.ecr_keep_images`, `force_delete = true` (classroom) |
| `infra/envs/local/variables.tf`, `outputs.tf` | `ecr_keep_images` (default 10, a test switch), `ecr_repository_urls` |
| `evidence/step10/test-*.ps1` | Test scripts used below |

## Commands and results
1. **Terraform** (`01-plan.txt`, `02-apply.txt`, `tf-debug-apply.log`):
   - `terraform init -plugin-dir` (offline, because this network resets IPv6 TLS connections to HashiCorp) found the new module.
   - `plan` → `4 to add`; `apply` → `4 added`.
   - Output: `todo-backend = localhost:4566/000000000000/us-east-1/todo-backend`, and the same for frontend.
   - The debug log has 92 HTTP requests, all to Floci (`localhost:4566`, plus one to `000000000000.localhost.floci.io:4566`, the s3control endpoint that resolves to 127.0.0.1).
   - A second `plan` → `No changes`.
2. **CLI** (`03-push.txt`): `describe-repositories` shows both repositories as IMMUTABLE with scanOnPush True. `get-lifecycle-policy` returns the rule as written.
3. **Login and push** (the commands students will use, `03-push.txt`):
   ```powershell
   $repos = terraform output -json ecr_repository_urls | ConvertFrom-Json
   aws ecr get-login-password | docker login --username AWS --password-stdin localhost:4566
   docker pull public.ecr.aws/nginx/nginx:1.27-alpine
   docker tag  public.ecr.aws/nginx/nginx:1.27-alpine "$($repos.'todo-frontend'):0.0.0-standin"
   docker push "$($repos.'todo-frontend'):0.0.0-standin"
   aws ecr describe-images --repository-name todo-frontend
   ```
   - "Login Succeeded". Both pushes worked, and `describe-images` lists the tag, digest, size and push time.
   - **The digest differs from the local one, which is expected.** Docker Desktop 29 (containerd store) keeps the multi-platform index locally and pushes only the platform it has. Docker prints "only the available single-platform image was pushed".
   - The ECR digests (`91fc9c39…` frontend, `a61cbd76…` backend) match the `linux/amd64` entries from `docker buildx imagetools inspect` of the source images.

### Section 6A results
| # | Control | Test | Expected | Got | Result |
|---|---|---|---|---|---|
| 1 | IMMUTABLE tag | push a **different** image as `0.0.0-standin` | rejected | `The image tag 0.0.0-standin already exists … cannot be overwritten because the tag is immutable`, exit 1. The tag still points at `a61cbd76…` | PASS |
| 2 | IMMUTABLE tag | push it under a **new** tag `lab-1` | accepted | exit 0 | PASS |
| 3 | Lifecycle, keep 10 | 3 images | nothing expires | 3 images stay | PASS |
| 4 | Lifecycle, keep 2 (`-var=ecr_keep_images=2`) | 3 images, wait | oldest (`0.0.0-standin`) expires within ~60 s | nothing expired after 180 s, or after a Floci restart plus 80 s. `lastEvaluatedAt` empty | **NOT ENFORCED on Floci** |
| 5 | Scan on push | `start-image-scan` | scan | `UnsupportedOperation` (stored only, as the docs say) | not available on Floci |
| 6 | Registry auth | `docker login` with a wrong password | rejected on AWS | `Login Succeeded` (as the docs say) | not enforced on Floci |
| 7 | ECS pulls from ECR | task with `<repo_url>:0.0.0-standin`, sg-frontend, app-a, **no local copy** of the image | RUNNING | RUNNING. The registry log shows the manifest GET, nginx start lines are in CloudWatch Logs, and the image is back in the local store after the pull (`07-…txt`) | PASS |
| 8 | ECS pulls from ECR | task with a tag that was never pushed (`9.9.9-never-pushed`) | fails | STOPPED: `failed to resolve reference … not found` | PASS |

Row 7 was run a second time without the local copy because `FLOCI_SERVICES_ECR_PREFER_LOCAL_IMAGES` defaults to true. The first run (`06-…txt`) could have used the laptop's copy instead of ECR.

4. **UI** (Floci UI 0.8.0):
   - `08-ui-ecr-repos.jpg`: ECR shows both repositories with URI, IMMUTABLE, Scan on Push "Yes" and AES256.
   - `09-ui-ecr-backend-json.jpg`: the repository's **JSON** tab shows the image (tag, digest, size, push time) and the lifecycle policy text. The Plain Text tab has no image list.
5. **Cleanup** (`05-cleanup-lab.txt`, and the end of `06`/`07`):
   - Lab images deleted with `batch-delete-image`. `keep_images` back to 10 (`apply`).
   - Temporary cluster, task definitions and log group removed, with 0 task containers left.
   - `terraform plan` → `No changes`.
   - Remaining state: one image `0.0.0-standin` in each repository.

## Findings and limits (for the course notes)
1. **The lifecycle sweep doesn't run on Floci 2.5.0**, although the docs describe one every 60 s.
   - The policy is validated, stored and shown in the UI, but nothing expires. `lastEvaluatedAt` stays empty (the docs say it should read the epoch, then the sweep time).
   - The registry log shows no reads from the sweep at all.
   - A Floci restart (done with no tasks running, so it was safe) didn't change this.
   - Course: teach the rule and show it in the UI JSON, plus a "Floci vs real AWS" box. A possible upstream issue needs your permission to post.
2. **Registry credentials are not checked.** Any `docker login` password works, and repository policies aren't enforced. ECR IAM must be taught as a concept.
3. **Scanning isn't performed.** `scan_on_push` is shown as "Yes", but there are no findings.
4. **The UI doesn't show repository tags** ("No tags returned"), although `list-tags-for-resource` returns Name, Project and ManagedBy. Images appear only in the JSON tab.
5. **Re-pushing the identical image** to an existing immutable tag completed without an error during cleanup. A different image was rejected (row 1). That is enough for the lesson.
6. **For Phase A:**
   - `docker build` on Docker Desktop 29 pushes an OCI **index** with attestation manifests (seen with the lab images).
   - Build the app images with `--platform linux/amd64 --provenance=false --sbom=false` so ECR holds one plain manifest per tag, which is easier to read in `describe-images` and the UI.
   - Students will see "only the available single-platform image was pushed" if the GHCR images are multi-platform. Explain it in the guide.

## Next
- **Step 11 (database):** `todo-db` ECS service, EFS volume, Cloud Map `db.todo.local`, password from SSM SecureString via the task's `secrets`. It doesn't need the app images (it uses the official Postgres image).
- **Phase A** must be done before Step 12. Then repeat the Step 10 push with the real GHCR images.
