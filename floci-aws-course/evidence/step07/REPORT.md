# Step 07 — S3: Terraform remote state and app file storage

**Date:** 2026-11-26
**Status:** PASS.
- Remote state in S3 with **S3-native locking** works.
- The attachments bucket works.
- Block Public Access is **enforced**, after one new Floci setting (`FLOCI_SERVICES_S3_ENFORCE_AUTH`).

**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4

## Goal
1. Move Terraform's state from a file on the laptop into an S3 bucket, with locking.
2. Create the private, versioned, encrypted `todo-attachments` bucket for files users attach to todos.

## Why
- **Remote state:** one shared copy of the truth, old versions kept, and a lock that stops two `terraform apply` runs at once.
- **Attachments bucket:** the backend stores uploads here (D10). It must never be readable by the public.

## Docs checked (2026-11-26)
- **Terraform 1.17 S3 backend:** `raw.githubusercontent.com/hashicorp/web-unified-docs/main/content/terraform/v1.17.x/docs/language/backend/s3.mdx`. The old path in `hashicorp/terraform` now returns 404.
  - `use_lockfile = true` enables locking with a `<key>.tflock` object.
  - `dynamodb_table` is "**Deprecated**", and "will be removed in a future minor version".
  - `endpoints` keys are `s3`, `sts`, `iam` and `dynamodb` (deprecated). `use_path_style` is supported.
  - "highly recommended that you enable Bucket Versioning".
  - S3-compatible stores are "best effort".
- **Floci S3:** https://floci.io/floci/services/s3/
  - Versioning, encryption, ownership controls and public access block are supported.
  - **`FLOCI_SERVICES_S3_ENFORCE_AUTH` defaults to false.** With it off, "every request is authorized regardless".
  - Conditional writes (`If-None-Match`) are **not documented**, so they were tested directly (below).

## Decision: DynamoDB lock table vs S3-native lock
The plan said "check whether DynamoDB locking or S3 native locking is supported". Terraform 1.17 deprecates the DynamoDB table, so we use **`use_lockfile = true`**. It needs S3 conditional writes, which Floci supports (tested: second `put-object --if-none-match "*"` → `412 PreconditionFailed`, `01-conditional-write-test.txt`, `07-`, `08-`). There is no DynamoDB table to create or explain.

## Files
| File | What it holds |
|---|---|
| `infra/bootstrap/providers.tf`, `main.tf` (new, own local state) | State bucket `floci-course-tfstate`: versioning, AES256, all 4 public-access blocks, `prevent_destroy` |
| `infra/envs/local/backend.tf` (new) | `backend "s3"`: bucket, key `envs/local/terraform.tfstate`, `profile = "floci"`, `encrypt`, `use_lockfile`, Floci `endpoints` for s3/sts, `use_path_style`. Comments explain why a backend can't use variables |
| `infra/modules/storage/main.tf` (new) | `todo-attachments`: versioning, AES256, `BucketOwnerEnforced`, all 4 public-access blocks, `force_destroy` variable |
| `infra/envs/local/main.tf`, `outputs.tf` | `module "storage"` (`force_destroy = true` for the classroom), output `attachments_bucket` |
| `floci/compose.yaml` | **`FLOCI_SERVICES_S3_ENFORCE_AUTH: "true"`** (commented). See below |

## Commands and results
1. **Bootstrap** (`infra\bootstrap`): `terraform init "-plugin-dir=<installed provider>"`, then `terraform apply` → `4 added` (`02-`, `03-`).
   - CLI: versioning `Enabled`, `AES256`, public access block `True True True True` (`04-`).
   - `terraform destroy` → `Error: Instance cannot be destroyed ... prevent_destroy`, as intended.
2. **Migrate** (`infra\envs\local`, after adding `backend.tf`): `terraform init -migrate-state -force-copy "-plugin-dir=..."` → `Successfully configured the backend "s3"` (`05-`).
   - `terraform state list` → 19 resources, now read from S3.
   - The local `terraform.tfstate` is 0 bytes.
   - `terraform plan` → `No changes`.
   - `aws s3 ls` shows `envs/local/terraform.tfstate` (35 KB), versioned.
3. **Lock test.**
   - A lock object was put in place as if a teammate were mid-apply. Then `terraform plan -lock-timeout=0` → **`Error: Error acquiring the state lock`**, `StatusCode: 412 ... PreconditionFailed`. It shows `Lock Info` with ID, Who and Operation (`09-lock-held-plan.txt`).
   - `terraform force-unlock -force <ID>` → `successfully unlocked`, the lock object was gone, and plan worked again (`10-`).
   - An earlier "two terminals" attempt (`06-lock-test.txt`) did **not** prove locking. User 1's lock had already been released when user 2 asked for it (the background job's `timeout` doesn't wait without a console). A trace (`tf-trace-user2.log`) showed Terraform sends `If-None-Match: *`. Floci then honoured it for every header combination tried (`08-`), and the held-lock test above is the valid proof.
4. **Attachments bucket:** `terraform apply` → `5 added` (`11-`, `12-`).
   - Debug log: 40 requests to `localhost:4566` and 1 to `000000000000.localhost.floci.io:4566` (S3 Control tags). **0 to AWS**.
   - Second plan → `No changes`.
   - CLI (`13-`): `Enabled`, `AES256`, `BucketOwnerEnforced`, public access block all `True`, 4 tags.

## Functional tests (`14-functional-s3.txt`, `15-`, `16-`)
| Test | Result |
|---|---|
| Upload `test/hello.txt` twice (v1, v2) | 2 versions listed. Latest = "version 2" |
| Download an older version by `--version-id` | "version 1 of my attachment" ✅ (versioning restores overwritten files) |
| Public bucket policy on `todo-attachments` | `AccessDenied`: BlockPublicPolicy works (even without the new setting) |
| **Anonymous GET, default Floci** | ❌ **HTTP 200** for the attachment **and the Terraform state file** |
| Anonymous GET / LIST, with `FLOCI_SERVICES_S3_ENFORCE_AUTH=true` | ✅ **403** on both buckets |
| Signed CLI, Terraform (remote state + lock), UI API, `check-floci.ps1`, with enforce-auth | ✅ all still work |
| Two-way proof on a temporary bucket | No policy → 403. Public-read policy with BPA off → **200**. BPA back on → **403**. So it enforces policy and doesn't just block every unsigned request |

### New Floci setting (needs your awareness)
`FLOCI_SERVICES_S3_ENFORCE_AUTH: "true"` was added to `compose.yaml`. Without it, anyone can read every S3 object with plain `curl`, including Terraform state, which may hold secrets later. Floci was recreated with no tasks or instances running, so the Step 4 ENI issue didn't arise. Nothing else changed behaviour.

## Check in Floci UI (Storage page)
- ✅ Both buckets are listed. `todo-attachments` shows Versioning `Enabled` and the 4 tags (`17-ui-attachments-bucket.jpg`).
- ✅ Browsing into `test/` lists the objects, and the preview shows the content (`18-ui-preview-object.jpg`).
- ✅ **Upload through the UI** works: `ui-upload.txt` appeared (`19-ui-upload-done.jpg`), and the CLI read it back. The test passed a file to the page's upload input from script, because the agent can't use the file picker. Students click **Upload**.
- The UI doesn't show encryption, ownership or public-access-block settings. Students check those with the CLI (commands in `13-`).
- All test objects were removed afterwards. The bucket is empty.

## Section 6A matrix row
| Control | Allowed test | Blocked test | Enforced on Floci | Real AWS |
|---|---|---|---|---|
| S3 block public access | Signed backend/CLI read → OK | Anonymous GET → **403** | **Yes, with `FLOCI_SERVICES_S3_ENFORCE_AUTH=true`** (default: no, 200) | 403 AccessDenied |

## Floci vs real AWS (for the student chapter)
- **Bucket names:** real names are global. Here they only need to be unique locally.
- **Who reads your files:** real S3 always checks who is calling. Floci does so only with `FLOCI_SERVICES_S3_ENFORCE_AUTH=true`, which our compose file sets.
- **Encryption:** stored and reported by `get-bucket-encryption`. `get-object` doesn't return a `ServerSideEncryption` header (shows `None`).
- **Lock versions:** each lock creates a new `.tflock` version in a versioned bucket (on real AWS too). A lifecycle rule that expires old versions keeps the bucket tidy. This is optional and not added.

## Problems met and fixes (go into the troubleshooting page)
| Problem | Cause | Fix |
|---|---|---|
| Terraform backend docs URL → 404 | HashiCorp moved its docs to the `web-unified-docs` repository | Use the new path (above) |
| `terraform init` can't reach the registry (IPv6 TLS reset, Step 3) | This Wi-Fi | `-plugin-dir` pointing at the provider already installed in `infra/envs/local/.terraform/providers` (verified in Step 3). Students on a normal network run `terraform init` |
| `terraform state list` → `Backend initialization required` | Ran after adding `backend.tf` but before `init -migrate-state` | Expected. Run `terraform init -migrate-state` first |
| Anonymous `curl` could read the state file | Floci's S3 auth check is off by default | `FLOCI_SERVICES_S3_ENFORCE_AUTH: "true"` in `compose.yaml` |

## Notes for later steps
- `infra/bootstrap/terraform.tfstate` stays local and is ignored by git. If it's lost, the bucket can be imported back (`terraform import aws_s3_bucket.state floci-course-tfstate`).
- Step 16 teardown: `terraform destroy` in `envs/local` leaves the state bucket (on purpose). A full reset is `docker compose down -v`.
