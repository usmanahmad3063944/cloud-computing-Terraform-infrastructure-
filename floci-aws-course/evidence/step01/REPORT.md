# Step 01 — Install prerequisites and start Floci

**Date:** 2026-11-26
**Status:** PASS with limitation. SG enforcement was accepted at startup but is not proven yet (that happens in Step 4).
**Platform:** native Windows 11 + PowerShell 5.1 + Docker Desktop (see `DECISIONS.md`: D1 changed from WSL, D2 RAM cap dropped)
**Versions:** Floci 2.5.0, Floci UI 0.8.0 (pulled, not started yet), Terraform 1.17.2, AWS provider 6.74.0 (not used yet), AWS CLI 2.42.4, Docker engine 29.9.2, Compose v5.1.4

## Docs checked (2026-11-26)
- https://github.com/floci-io/floci (README) and /releases: 2.5.0 is "Latest", released 2026-11-15
- https://floci.io/floci/services/ and https://floci.io/floci/services/ec2/
- https://floci.io/floci/configuration/environment-variables/
- https://github.com/floci-io/floci-ui (README) and /releases: 0.8.0 is "Latest", released 2026-11-24

## Machine
| Item | Value |
|---|---|
| OS | Windows 11 Home 10.0.26300, PowerShell 5.1.26100 |
| Docker | Docker Desktop, engine 29.9.2, `OSType=linux`, **rootful**, context `desktop-linux` |
| Memory seen by Docker | 15.55 GiB (no cap, per D2 change) |
| CPUs | 12 |

## Commands run and results (PowerShell)
1. `docker pull floci/floci:2.5.0`, `floci/floci-ui:0.8.0`, `alpine/socat:latest` → all pulled. Image config: `WorkingDir=/app`, runs as root, `FLOCI_STORAGE_PERSISTENT_PATH=/app/data`, `VOLUME /app/data`, exposes 4566.
2. Terraform: `scoop install terraform@1.17.2` → `Terraform v1.17.2 on windows_amd64`. SHA256 `2244b7a3…3024` matches HashiCorp's `terraform_1.17.2_SHA256SUMS`. Students use winget instead (see `versions.md`).
3. AWS CLI: the MSI install already on the machine is `aws-cli/2.36.29`. Upgrading needs an elevated MSI install.
4. `cd floci; docker compose config -q` → valid. `docker compose up -d` → created network `floci_default`, volume `floci_floci-data` and container `floci`.
5. Startup log (key lines):
   - `=== AWS Local Emulator 2.5.0 Starting ===`
   - `Storage:   persistent  Path: /app/data`
   - `IAM:       policy enforcement disabled (set FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED=true to enforce)`
   - `EC2 IMDS server listening on port 9169`
   - `Detected current Docker network for spawned containers: floci_default (172.18.0.2)`
   - `started in 0.292s. Listening on: http://0.0.0.0:4566`
6. `. .\floci\env.ps1` → `AWS CLI now targets Floci at http://localhost:4566 (profile floci)`
7. `.\scripts\check-floci.ps1` →
   ```
   [OK]   floci container is running
   [OK]   health endpoint: version 2.5.0, 136 services
   [OK]   STS identity: account 000000000000
   [OK]   default VPC: vpc-default-us-east-1
   All checks passed.
   ```
   The health endpoint is `GET http://localhost:4566/_floci/health`. It returns `{"version":"2.5.0","edition":"community","services":{...}}`. All 136 services are `running`, including ec2, ecs, ecr, elbv2, autoscaling, iam, ssm, s3, logs, monitoring, sns and rds.
8. `aws sts get-caller-identity` → account `000000000000`, ARN `arn:aws:iam::000000000000:root`.
9. `aws ec2 describe-vpcs` → default VPC `vpc-default-us-east-1`, `172.31.0.0/16`.
10. Persistence test: `aws s3 mb s3://step01-persist-test`, then `docker compose restart`, then `aws s3 ls` → the bucket is still there (`PERSIST_OK`). Removed afterwards.
11. `docker stats` → floci at **78.5 MiB** RAM idle.

## Pass criteria
| Check | Result |
|---|---|
| Health endpoint responds | PASS |
| STS returns an identity | PASS |
| Default VPC is listed | PASS |

## Recorded items
- **Docker mode:** rootful, Linux containers (Docker Desktop engine in its WSL2 VM). The shell (PowerShell vs Ubuntu) makes no difference to Floci, because the engine is the same.
- **SG enforcement:** `FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED=true` is set in the container. Floci started with no errors or warnings about it. Nothing about SG enforcement is logged at startup: the nftables helper (`floci/network-helper:local`) is built when it is first needed. **Real enforcement is not proven yet.** That is Step 4 (allowed and blocked tests).
- **IAM enforcement:** off by default. It must be turned on before the Section 6A IAM tests.
- **First attempt was in WSL (superseded).** Step 1 first passed from a WSL Ubuntu shell with the same results. The instructor then switched D1 to native Windows. All WSL-side changes were reverted on 2026-11-26:
  - Removed Terraform and the AWS CLI from `~/.local`.
  - Removed the AWS exports from `~/.bashrc`.
  - Removed `~/floci-aws-course` and `~/tmp-install`.
  - Removed the `alpine:3.20` image.
  - Verified that `terraform` and `aws` are not found in a WSL login shell and that no `AWS_*` variables are set.
  - Kept only the `[floci]` profile in `C:\Users\<you>\.aws`, which WSL also links to and which Windows uses.

## Problems met and fixes (go into the troubleshooting page)
| Problem | Cause | Fix for students |
|---|---|---|
| `failed to connect to the docker API at npipe:////./pipe/dockerDesktopLinuxEngine` | Docker Desktop not running | Start Docker Desktop and wait for "Engine running". |
| `docker.exe` on PATH is `C:\Program Files\Rancher Desktop\...` | Rancher Desktop also installed | It still works when the context is `desktop-linux` (`docker context show`). Safest: quit or uninstall Rancher Desktop so only one engine exists. |
| A bind-mounted `./data` folder ended up with files owned by root that the user could not delete | The Floci container runs as root | Use the Docker named volume `floci-data` (already in `compose.yaml`). Wipe it with `docker compose down -v`. |
| `~/.aws` credentials and config are shared | The AWS CLI reads `C:\Users\<you>\.aws` | Setting up the course only adds a `[floci]` section, so an existing `[default]` profile is untouched. Never set `AWS_PROFILE`/`AWS_ENDPOINT_URL` as permanent Windows variables. Dot-source `floci\env.ps1` in each course window. |
| Old Terraform (`1.12.2`) found first on PATH | Earlier install (scoop or other) | `terraform version` must print 1.17.2. Remove or upgrade the old one. |
| `.\scripts\check-floci.ps1 cannot be loaded because running scripts is disabled` (expected on fresh machines; not hit here) | PowerShell execution policy | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, to be verified on a clean machine. |

## Floci limitations noted (from docs, not yet tested)
- SG enforcement does not emulate VPC routing, NACLs, NAT or peering.
- On Docker Desktop for Windows, container IPs cannot be reached from the host. Ports are published on host ports instead (30000–30999 for apps, 2200–2299 for SSH).
- The built-in console (`/_floci/ui`) starts `floci/floci-ui:0.7.0` by default, which is older than the pinned 0.8.0. Step 2 decides how to run the UI.

## Re-check after AWS CLI upgrade
- Instructor ran `msiexec /i https://awscli.amazonaws.com/AWSCLIV2-2.42.4.msi` → `aws-cli/2.42.4 Python/3.14.10 Windows/11 exe/AMD64`. `check-floci.ps1` → all 4 checks OK.

## Amended in Step 3 (2026-11-26)
- Added `endpoint_url = http://localhost:4566` to the `floci` profile (`aws configure set endpoint_url http://localhost:4566 --profile floci`). It acts as a safety net, so unlisted services never reach real AWS. With only `AWS_PROFILE=floci` set, `aws sts get-caller-identity` → `000000000000`. `check-floci.ps1` re-run → all 4 checks OK.

## Still open
- Screenshots start in Step 2 (there is no UI yet).
