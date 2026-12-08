# Step 02 — Start Floci UI and confirm it sees Floci

**Date:** 2026-11-26
**Status:** PASS with limitation. NACLs, NAT gateways and Auto Scaling are **not visible** in the UI, so students use the CLI for those.
**Versions:** Floci 2.5.0 (`sha256:a0fbf944…9e19`), Floci UI 0.8.0 (`sha256:834372c0…96a2`), AWS CLI 2.42.4, Docker engine 29.9.2
**Instructor decision:** run the UI as a pinned Compose service (option A), not Floci's built-in console.

## Docs checked (2026-11-26)
- https://github.com/floci-io/floci-ui (README: run methods, env vars, support matrix) and /releases (0.8.0 = Latest, 2026-11-24)
- https://hub.docker.com/r/floci/floci-ui/tags (`0.8.0` and `latest` share the same digest)
- https://floci.io/floci/configuration/environment-variables/ (`FLOCI_SERVICES_UI_*`)

## What we changed and why
`floci/compose.yaml`:
- **New service `floci-ui`:** image `floci/floci-ui:0.8.0`, port `4500:4500`, `FLOCI_ENDPOINT=http://floci:4566`, dummy credentials, region `us-east-1`.
  - It reaches Floci by its Compose service name. Inside a container, `localhost` means the container itself.
  - `depends_on: floci: condition: service_healthy`, so the UI starts only after Floci is healthy. The Floci image has its own healthcheck.
  - Healthcheck: `wget -q -O- http://localhost:4500/api/health`. The path comes from the image label `io.floci.console.health-path`. `wget` is in the image (Alpine), while `curl` is not.
- **On `floci`:** `FLOCI_SERVICES_UI_ENABLED=false` turns off the built-in console sidecar. Otherwise it could start a second UI (0.7.0, Floci 2.5.0's default) with the same container name.

## Commands run and results (PowerShell)
1. `docker image inspect floci/floci-ui:0.8.0`: Alpine, `cmd=./server`, `PORT=4500`, exposes 4500, runs as root, no built-in healthcheck. Labels: `io.floci.console.health-path=/api/health`, `io.floci.console.contract=2`, `version=0.8.0`.
2. `cd floci; docker compose up -d`: Floci was recreated (new env var), the UI started after Floci became `Healthy`.
3. `docker ps`:
   ```
   floci-ui  floci/floci-ui:0.8.0  Up (healthy)  0.0.0.0:4500->4500/tcp
   floci     floci/floci:2.5.0     Up (healthy)  0.0.0.0:4566->4566/tcp
   ```
4. `curl.exe -s http://localhost:4500/api/health` → `{"status":"ok","endpoint":null,"error":null,"console":{"name":"floci-ui"}}`
5. `curl.exe -s http://localhost:4500/api/clouds/aws/status` → `{"cloud":"aws","adapterRegistered":true,"runtime":"reachable","endpoint":"http://floci:4566","region":"us-east-1",...}`
6. `http://localhost:4566/_floci/ui` now shows only Floci's own landing dashboard. No extra UI container started (checked with `docker ps -a`).
7. Browser at `http://localhost:4500` (it redirects to `/console/aws`). The header shows **Connected http://floci:4566**, the runtime card shows **Runtime reachable**, and 39 of 44 services are available. Screenshot `01-console-home-connected.jpg`.

## Functional test (both directions)
| Direction | Action | Result | Evidence |
|---|---|---|---|
| CLI → UI | `aws s3 mb s3://step02-ui-test`, then `aws s3 cp hello.txt s3://step02-ui-test/hello.txt` | The bucket appears under **Storage** and the object `hello.txt` (20 B) appears in the object browser | `02-cli-bucket-visible-in-ui.jpg`, `03-cli-object-visible-in-ui.jpg` |
| UI → CLI | In the UI: **Empty bucket** (confirmation dialog), then the row's **Delete** (inline **Confirm**) | The UI shows "No S3 Storage found". `aws s3 ls` prints nothing. `aws s3api head-bucket --bucket step02-ui-test` → `(404) Not Found` | `04-ui-empty-bucket-confirm.jpg`, `05-ui-bucket-deleted.jpg` |

## Pass criteria
| Check | Result |
|---|---|
| UI healthy, AWS runtime reachable | PASS |
| Resources created by CLI are visible in UI | PASS |
| Changes made in UI are visible in CLI | PASS |

## What the UI shows (sidebar for Floci UI 0.8.0 + Floci 2.5.0)
URL pattern: `http://localhost:4500/cloud-explorer/aws/<slug>`.

| Course needs | UI page (slug) | What it shows | Visible? |
|---|---|---|---|
| EC2 instances, AMIs | Compute (`compute`) | 31 built-in AMIs listed. "Launch instance" button. Instances will be checked in Step 4 | Yes (instances to verify) |
| VPC, subnets, SGs, IGW, route tables, EIPs, key pairs | Networking (`networking`) | Sections: Security Groups, Key Pairs, VPCs (with "Wizard"), Subnets, Internet Gateways, Route Tables, Elastic IPs. The default VPC, 3 default subnets, `igw-default`, `rtb-default` and `sg-default-us-east-1` are listed | Yes |
| **NACLs** | — | No section | **No**: use `aws ec2 describe-network-acls` |
| **NAT gateways** | — | No section | **No**: use `aws ec2 describe-nat-gateways` |
| ALB, target groups, listeners | ELB (`loadbalancing`) | Empty, "Create load balancer" button. Target groups and listeners to check in Step 13 | Yes (detail to verify) |
| **Auto Scaling groups** | — | No sidebar entry | **No**: use `aws autoscaling describe-auto-scaling-groups` |
| ECR | ECR (`registry`) | Empty, "Create repository" | Yes |
| S3 | Storage (`storage`) | Buckets plus an object browser (upload, download, delete, empty) | Yes, tested |
| IAM | Identity (`identity`) | Tabs: users, roles, policies. **No instance-profile tab** | Partial: use `aws iam list-instance-profiles` |
| SSM Parameter Store | Parameter Store (`parameters`) | Empty, "Create parameter" | Yes |
| CloudWatch alarms | CloudWatch (`cloudwatch`) | Empty, "Create alarm" | Yes |
| CloudWatch Logs | CloudWatch Logs (`logs`) | Listed in the sidebar | Yes (to verify in Step 15) |
| SNS | SNS (`sns`) | Listed in the sidebar | Yes (to verify in Step 15) |
| RDS (optional) | Database (`database`) | Listed in the sidebar | Yes (optional step) |

## Memory (`docker stats`)
| Container | RAM |
|---|---|
| floci | 85.3 MiB |
| floci-ui | 87.5 MiB |
| **Total** | **~173 MiB** |

## Problems met and fixes (go into the troubleshooting page)
| Problem | Cause | Fix |
|---|---|---|
| Typing `http://localhost:4500/cloud-explorer/aws/elb` shows "AWS has no service called elb" | The UI's slugs are generic names, not AWS service codes (`loadbalancing`, `registry`, `identity`, `parameters`) | Navigate with the sidebar, or use the slug table above. |
| `docker compose up -d` in PowerShell prints red `NativeCommandError` text around "Container floci Recreate" | Windows PowerShell 5.1 shows anything a native program writes to stderr as an error. Compose writes progress to stderr | Harmless. Check the result with `docker ps`. Don't add `2>&1`. |
| The Console Home says "Compute: 31 resources" on a fresh install | These are Floci's built-in AMIs, not instances | Expected. |
| The UI lists Azure, GCP and OCI as "available" | The UI supports several clouds. We only run the AWS emulator | Ignore them. The course uses only AWS. |

## Floci vs real AWS (for the student chapter)
- Floci UI is not the AWS Console. It covers most of the services we use, but NACLs, NAT gateways, Auto Scaling groups and IAM instance profiles are not shown in 0.8.0. The guide gives the CLI command for each one.
- Deleting a bucket in the UI asks for confirmation once (a dialog for Empty, an inline Confirm for Delete). Real AWS asks you to type the bucket name.
