# Step 03 — Point Terraform at Floci

**Date:** 2026-11-26
**Status:** PASS with limitation. The full `init → plan → apply → destroy` cycle works, and the final run made **zero** requests to `*.amazonaws.com`. Two limits:
- This Wi-Fi network resets IPv6 TLS to HashiCorp, so the provider was installed from a GPG-verified local mirror instead of `terraform init` downloading it.
- The S3 Control endpoint depends on the public DNS name `localhost.floci.io`.

**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4

## Docs checked (2026-11-26)
The Registry pages are rendered with JavaScript, so we read the same docs from the provider source at tag `v6.74.0`:
- https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.74.0/website/docs/guides/custom-service-endpoints.html.markdown
- https://raw.githubusercontent.com/hashicorp/terraform-provider-aws/v6.74.0/website/docs/index.html.markdown

**Endpoint precedence**, highest first:
1. `endpoints` block in the provider
2. `AWS_IGNORE_CONFIGURED_ENDPOINT_URLS`
3. `AWS_ENDPOINT_URL_<SERVICE>`
4. `AWS_ENDPOINT_URL`
5. Service-specific shared config
6. Base `endpoint_url` in shared config (the profile)
7. The real AWS endpoint

## Final provider design (`infra/envs/local/providers.tf`)
| Setting | Why |
|---|---|
| `providers.tf` in `infra/envs/local/` (not `infra/`) | Terraform only reads `.tf` files in the folder it runs in. Modules must not contain provider blocks. |
| `required_version = "~> 1.17.0"`, provider `version = "6.74.0"` | Pinned versions. |
| `profile = "floci"` | Credentials (`test`/`test`) **and** `endpoint_url = http://localhost:4566` come from the local `floci` profile. The `endpoint_url` is a **safety net**: any service not listed in `endpoints` still goes to Floci (layer 6 in the precedence list above) instead of real AWS (layer 7). |
| `endpoints { ... }` with 14 services, including `s3control` | Highest precedence. Works even if `floci\env.ps1` was not loaded. Documents which services the course uses. |
| `s3control = "http://localhost.floci.io:4566"` | See finding 1 below. |
| `allowed_account_ids = ["000000000000"]` | Terraform refuses to run if its identity is in any other account. This is why STS validation is kept (no `skip_credentials_validation`). |
| `skip_metadata_api_check = true` | There is no IMDS on a laptop. |
| `s3_use_path_style = true` | `<bucket>.localhost` does not resolve on Windows. |
| `default_tags` `Project=floci-aws-course`, `ManagedBy=terraform` | Shown in the UI, so students can tell what Terraform made. |

## Findings (important for the student guide)
### 1. One request went to real AWS until `s3control` was configured
- **First apply:** the bucket was created in Floci, but the provider then read bucket tags through **S3 Control** (`ListTagsForResource`), which was not in `endpoints`. It went to `https://000000000000.s3-control.us-east-1.amazonaws.com/...` and got `403 AccessDenied`.
  - No harm: the keys were the fake `test`/`test` and the account doesn't exist.
  - But it proves an unlisted service leaks to real AWS. `allowed_account_ids` did **not** stop it, because that check covers only the provider's caller identity, not each request.
- **Backstop test** (profile `endpoint_url` added, still no `s3control`): the same call went to `http://000000000000.localhost:4566` instead. No AWS traffic, but it failed with `lookup 000000000000.localhost: no such host`. The S3 Control client puts the account ID in front of the host name, and Windows doesn't resolve subdomains of `localhost`.
- **Fix:** `s3control = "http://localhost.floci.io:4566"`. `Resolve-DnsName 000000000000.localhost.floci.io` → `127.0.0.1, ::1`. Floci's own log lists `localhost.floci.io` among the names it serves. `ListTagsForResource` → **200**.
- **Final plan + apply debug log** (`tf-debug-final-apply.log`): 35 requests to `http://localhost:4566`, 2 to `http://000000000000.localhost.floci.io:4566`, **0 to `amazonaws.com`**.

### 2. Network: IPv6 TLS to HashiCorp is reset on this Wi-Fi
| Test | Result |
|---|---|
| `curl.exe https://www.google.com` | 200 |
| `curl.exe https://github.com` | timeout at first, 200 later |
| `curl.exe -6 https://releases.hashicorp.com/` | exit 35, `Recv failure: Connection was reset` during the TLS handshake |
| `curl.exe -4 https://releases.hashicorp.com/` | **200** (after the instructor changed networks; the Wi-Fi profile name stayed the same) |
| `netsh winhttp show proxy` | Direct access |

Terraform tries IPv6 first and does not fall back to IPv4 when the reset happens after the TCP connection is made, so `terraform init` failed.
- **Workaround used (no system settings changed):** downloaded `terraform-provider-aws_6.74.0_windows_amd64.zip`, `..._SHA256SUMS` and `..._SHA256SUMS.72D7468F.sig` with `curl.exe -4`, plus HashiCorp's public key from `https://www.hashicorp.com/.well-known/pgp-key.txt`. Then:
  - `gpg --verify` (throwaway keyring) → **Good signature** from "HashiCorp Security", primary key `C874 011F 0AB4 0511 0D02 1055 3436 5D94 72D7 468F`.
  - `sha256sum -c` → **OK**.
  - `terraform init "-plugin-dir=<mirror>"`, with the zip at `<mirror>\registry.terraform.io\hashicorp\aws\`.
- The GitHub release `v6.74.0` has 0 assets, so the provider can only be downloaded from HashiCorp.
- `.terraform.lock.hcl` therefore has only the `h1:` hash for `windows_amd64` (`h1:BT+sqgXa/XnH4zgVgG2ZEda3WVr6wSJyJbcv64hBTtg=`). On a working network, run `terraform providers lock -platform=windows_amd64` to add the registry `zh:` hashes.

## Commands run and results (no `env.ps1` loaded: `AWS_PROFILE` and `AWS_ENDPOINT_URL` empty)
1. `aws configure set endpoint_url http://localhost:4566 --profile floci` → the `[profile floci]` section now has `endpoint_url`. `[default]` was not touched.
2. `terraform fmt -check -recursive` → OK. `terraform validate` → `Success! The configuration is valid.`
3. `terraform init "-plugin-dir=..."` → initialized (`01-init.txt`).
4. `terraform plan "-out=step03.tfplan"` → `Plan: 1 to add` (`02-plan.txt`).
5. First `terraform apply` → bucket created, then the S3 Control 403 error (finding 1, `03-apply.txt`).
6. Backstop refresh → `no such host` (`04-backstop-refresh.txt`). After the `s3control` fix: refresh OK (`05-s3control-refresh.txt`).
7. Final plan → `aws_s3_bucket.smoke_test is tainted, so must be replaced`, `Plan: 1 to add, 0 to change, 1 to destroy`. Apply → done in **12 s** (`06-apply.txt`).
8. CLI: `aws s3api list-buckets` → `["step03-terraform-smoke-test"]`. `get-bucket-tagging` → `ManagedBy=terraform`, `Project=floci-aws-course`.
9. UI: Storage shows the bucket with Tags `ManagedBy terraform`, `Project floci-aws-course` (`07-ui-bucket-with-tags.jpg`).
10. `terraform destroy -auto-approve` → `Destroy complete! Resources: 1 destroyed.` (`08-destroy.txt`). `terraform state list` is empty.
11. CLI: `aws s3 ls` → empty. `head-bucket` → `404 Not Found`. UI: "No S3 Storage found" (`09-ui-after-destroy.jpg`).

## Pass criteria
| Check | Result |
|---|---|
| `terraform init` / `plan` / `apply` / `destroy` complete | PASS |
| Resource visible in Floci UI | PASS (with tags) |
| No calls to real AWS | PASS in the final run (0 `amazonaws.com` requests). The first run leaked 1 harmless request, which has been fixed. |

## Memory (`docker stats`)
floci 86.6 MiB, floci-ui 61.3 MiB → about **148 MiB**.

## Problems met and fixes (go into the troubleshooting page)
| Problem | Cause | Fix |
|---|---|---|
| `terraform plan -out=step03.tfplan` → `Too many command line arguments` | Windows PowerShell 5.1 splits `-out=step03.tfplan` at the dot | Quote it: `terraform plan "-out=step03.tfplan"` (verified). |
| `terraform init` → `could not connect to registry.terraform.io ... forcibly closed by the remote host` | The network resets IPv6 TLS to HashiCorp (CloudFront) | Try another network or a VPN. Check with `curl.exe -4 https://releases.hashicorp.com/` vs `-6`. Instructor fallback: the verified provider zip and `terraform init "-plugin-dir=<folder>"` (verified). |
| `listing tags for S3 ... S3 Control: ListTagsForResource ... 403 ... amazonaws.com` | `s3control` endpoint missing, so the call went to real AWS | Add `s3control` to `endpoints` (done). The profile `endpoint_url` safety net prevents real-AWS calls in future. |
| `lookup 000000000000.localhost: no such host` | S3 Control puts the account ID in front of the host name. Windows doesn't resolve `*.localhost` | Use `http://localhost.floci.io:4566` for `s3control` (done). Needs working DNS. |
| `aws_s3_bucket.smoke_test is tainted, so must be replaced` | The earlier apply failed after creating the bucket | Expected. Apply again. |

## Floci vs real AWS (for the student chapter)
- On real AWS there is no `endpoints` block: the provider finds every service by itself. Here, every service must point to Floci, and the profile `endpoint_url` catches any we forget.
- `allowed_account_ids` is a good habit on real AWS too, to avoid applying to the wrong account.

## Change to an earlier step
- **Step 1 is amended:** the student guide's profile setup must also run `aws configure set endpoint_url http://localhost:4566 --profile floci`. Then the AWS CLI also reaches Floci without `AWS_ENDPOINT_URL`. `floci\env.ps1` stays, to select the profile. Step 1's checks still pass (re-run below).
