# Terraform-basics guide: verification report (2026-11-27)

Guide: `docs/student-guide/terraform-basics/` (README + chapters 00–09). Labs: `labs/terraform-basics/01`–`08`.
Versions: Floci 2.5.0, Floci UI 0.8.0, Terraform 1.17.2, AWS provider 6.74.0, AWS CLI 2.42.4.

## Method

- Every lab: `init` (offline plugin dir, because of this network's IPv6 problem) → `validate` → `plan -out` → `apply` → UI check → `destroy`. Logs: `<lab>.log`, `<lab>-destroy.log`.
- Every "Try it" and quoted output in the chapters was rerun by `verify-chapters.ps1` (log `verify-chapters.log`). Files it edits are restored.
- Lab 08 command tour: `test-commands.ps1` → `08-commands-tour.log`.
- Credential order (ch 6): `test-credentials.ps1` → `06a-credentials.log`. Every case runs in a child shell whose `AWS_SHARED_CREDENTIALS_FILE`/`AWS_CONFIG_FILE` point to temporary files with only a dummy `[floci]` profile, so the real `~/.aws` files are never read.
- UI: every page named in the chapters opened in the Floci UI; screenshots `ui-01`…`ui-07`.

## Results

| Check | Result |
|---|---|
| All 10 lab folders: validate, apply, destroy | Pass. Destroy left nothing (`tf-lab*` checked in SSM, SQS both regions, S3, IAM, SNS, DynamoDB, Logs, SGs) |
| Data sources (ch 4) | account 000000000000, us-east-1, 3 AZs, default VPC 172.31.0.0/16 with 3 subnets, AL2023 AMI `ami-0abcdef1234567891`, CLI-made bucket read |
| Data source finds nothing | `reading S3 Bucket (tf-lab04-made-by-cli): couldn't find resource` |
| `ignore_changes` / `prevent_destroy` | No changes after a CLI edit / `Instance cannot be destroyed` |
| `for_each` remove one key | exactly 1 to destroy |
| Alias in us-west-2 (ch 5) | Two queues, ARNs differ by region. UI shows only the us-east-1 one |
| Provider 6 per-resource `region` | Replacing `provider = aws.west` with `region = "us-west-2"`: only the alias's default tag changes. `us-west-1`: `region ... # forces replacement` |
| Credential order (ch 6) | provider `profile` > key env vars > `AWS_PROFILE`. 12-digit key 111111111111 → `AWS account ID not allowed`. Nothing set → `No valid credential sources found` |
| Assume role (ch 6) | caller `assumed-role/tf-lab06-reader/terraform-lab06`; read allowed; write → `AccessDeniedException ... ssm:PutParameter` |
| Locals/outputs (ch 7) | merge/jsonencode OK; `sensitive` hidden in list, shown by name and `-raw`; value in state in plain text; precondition fails with the custom message |
| Commands (ch 8) | fmt, validate (needs init), plan -out/show/apply, stale plan refused, state list/show, output, console, drift from **UI tag edit** and CLI detected and reverted, -refresh-only, -replace, plan -destroy, destroy |


## Chapters 10 to 13 (added 2026-11-29)

Lab folders `labs/terraform-basics/10-variables`, `11-collections`, `12-modules`, `13-remote-state`. Output in `10-*.txt` to `13-*.txt` here, raw; `python -I tools/clean.py <file>` prints one without the PowerShell error wrappers, BOM, CRLF and `Refreshing` lines.

| Check | Result |
|---|---|
| Variables (ch 10) | 4 added / 4 destroyed. Validation refuses a bad environment, retention days, CIDR and type; a missing required variable → `No value for required variable`; precedence default < `TF_VAR_` < `terraform.tfvars` < `-var-file` / `-var` (`TF_VAR_` loses to tfvars); `nullable` + `coalesce`; a sensitive variable can't feed a plain output ("Output refers to sensitive values") but is in the state |
| Collections (ch 11) | 12 resources: subnets from a map of objects, filtered map with `startswith`, SG rules keyed by port, `dynamic "statement"` plus an optional one, IGW with on/off `count`. Removing one map key destroys only that subnet. `pitfall.tf.off`: `toset` of IDs → `Invalid for_each argument` |
| Modules (ch 12) | 11 resources from 2 local modules called 5 ways (single, `for_each`, `count`, wired outputs). SNS publish → SQS receive works. Missing argument, no `init` and a bad name each give the expected error |
| Remote state (ch 13) | Bootstrap bucket with versioning, AES256, Block Public Access. `init -migrate-state` moves local state to S3; a second apply during a running one → lock error (HTTP 412); plain secret visible in state, ephemeral + `value_wo` secret absent; rotating `password_version` adds a state version. All destroyed |

## Findings added to the guide

- **UI gaps:** no region picker (us-east-1 only); SSM values withheld (`valueWithheld: true`); SQS tags and redrive not shown; log-group tags not shown; IAM inline policies not shown; S3 object content not previewed. Each chapter gives the CLI alternative. All listed in chapter 9.
- **Floci differences:** SQS URLs `http://floci:4566/...` without region; SQS create takes ~25 s in Terraform; fixed AMI ID; 12-digit key = account ID.
- **Terraform behaviour shown in the UI:** `aws_security_group` removes AWS's default allow-all egress rule (UI: outbound rules 0).
- **PowerShell:** `-replace=a.b` and `-out=x.y` must be quoted; `fmt -diff` needs a `diff` program Windows lacks.
- During the first credential experiment, broken inline quoting left the variables unset, and the provider fell back to `[default]`. That key went only to the local Floci STS endpoint (pinned to localhost in the lab) and was rejected. Its value was never read or printed. All later runs used isolated credential files.

## Not covered / open

- `terraform init` from the public registry was not run on this network (IPv6 TLS reset). Students on normal networks download the provider; chapter 1 troubleshooting covers a blocked registry.
- SNS and DynamoDB UI pages were checked for listing only.
