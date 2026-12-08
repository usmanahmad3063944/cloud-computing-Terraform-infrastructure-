# Step 05 — Network module: VPC, subnets, IGW, NAT, route tables

**Date:** 2026-11-26
**Status:** PASS. Two small UI gaps: the NAT gateway is checked with the CLI, and the UI shows its Elastic IP as "unassociated".
**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4

## Goal
Build the course network with Terraform: one VPC (`10.0.0.0/16`), 6 subnets in 2 Availability Zones, an internet gateway, a NAT gateway with an Elastic IP, and public and private route tables.

## Why
Every later resource lives in this network. The ALB goes in the public subnets, the frontend and backend tasks in the app subnets, and Postgres in a db subnet. On real AWS the route tables decide what can reach the internet. Public subnets go out through the internet gateway. Private subnets can only go out through the NAT gateway, and nothing on the internet can start a connection to them.

## Docs checked (2026-11-26)
- Floci EC2: https://floci.io/floci/services/ec2/
  - CreateVpc/Subnet, internet gateways, NAT gateways, Elastic IPs, route tables and associations are supported.
  - SG enforcement "does not emulate VPC routing, NACLs, NAT gateways, or peering".
  - Each VPC is backed by a Docker network, created lazily, using the declared CIDR unless Docker already holds that range. Elastic IPs come from `203.0.113.0/24`.
- AWS provider 6.74.0 resources: `aws_vpc`, `aws_subnet`, `aws_internet_gateway`, `aws_eip`, `aws_nat_gateway`, `aws_route_table`, `aws_route_table_association`.

## Files
| File | What it holds |
|---|---|
| `infra/modules/network/main.tf` | VPC, subnets (one `for_each` block), IGW, EIP, NAT, 2 route tables, associations. Every block is commented |
| `infra/modules/network/variables.tf` | Inputs, with a `validation` that tier is public/app/db |
| `infra/modules/network/outputs.tf` | `vpc_id`, `subnet_ids`, `public/app/db_subnet_ids`, `nat_gateway_id` |
| `infra/envs/local/main.tf` | `module "network"` (replaces the Step 3 smoke test) |
| `infra/envs/local/variables.tf`, `terraform.tfvars`, `outputs.tf` | The layout from plan Section 4 |

## Commands (PowerShell, from `infra\envs\local`)
1. `docker network ls` + `inspect`: no Docker network already uses `10.0.0.0/16`, so Floci keeps our CIDR.
2. `terraform fmt -recursive ..\..` → OK. `terraform get` (installs the local module, so no registry access is needed). `terraform validate` → `Success!`
3. `terraform plan "-out=step05.tfplan"` → `Plan: 18 to add` (`03-plan.txt`).
4. `terraform apply step05.tfplan` → `Apply complete! Resources: 18 added` in **23 s** (`04-apply.txt`).
   - The debug log (`tf-debug-apply.log`) shows 77 requests, all to `localhost:4566`, and **0 to AWS**.
   - The log mentions `amazonaws.com` only inside response XML namespaces, not as request hosts.
5. `terraform plan -detailed-exitcode` again → `No changes` (exit 0), so there is no drift.

## Check with the CLI (`06-cli-checks.txt`)
| Resource | Result |
|---|---|
| VPC | `todo-vpc` `10.0.0.0/16` available. DNS support and hostnames are `True`. Tags `Name`, `Project`, `ManagedBy` |
| Subnets | 6, with the right CIDR/AZ. `MapPublicIpOnLaunch` is True only for public-a/b. `Tier` tag set |
| Internet gateway | `todo-igw`, attached to `todo-vpc` |
| NAT gateway | `available` in `todo-public-a`, public IP `203.0.113.1` |
| Elastic IP | `203.0.113.1`, domain `vpc` |
| Route tables | `todo-rt-public`: `10.0.0.0/16 local`, `0.0.0.0/0 → igw` (2 subnets). `todo-rt-private`: `0.0.0.0/0 → nat` (4 subnets). Plus the VPC's unnamed **main** route table, which AWS also creates automatically |

## Check in Floci UI (Networking page)
- ✅ VPC `todo-vpc`, all 6 subnets with CIDRs, `todo-igw` "attached: vpc-…", both route tables plus the main one, and the Elastic IP (`01-ui-networking-vpcs.jpg`).
- ✅ The route table details show the routes and targets, e.g. `0.0.0.0/0 → nat-…` (`02-ui-rt-private-nat-route.jpg`).
- ❌ **NAT gateways have no section in the UI.** Students check with `aws ec2 describe-nat-gateways`.
- ⚠️ The UI shows the Elastic IP as "unassociated", although the NAT gateway uses it (the CLI shows the NAT with `203.0.113.1`).

## Functional test (`07-functional-sg-test.txt`)
This re-checks the Step 4 results inside the course VPC instead of the default VPC. Temporary CLI resources were used and then removed: 3 SGs, Cloud Map `todo.local`, and ECS cluster `step05`.
- The Postgres task in `db-a` got ENI `10.0.21.10`, an address from our subnet. Cloud Map registered its reachable address.
- Probe task in `app-a` with `step05-backend` (ENI `10.0.11.10`) → `db.todo.local:5432` **ALLOWED** 6/6.
- Probe task in `app-a` with `step05-frontend` (ENI `10.0.11.11`) → **BLOCKED** 6/6.
- So subnets, Cloud Map and SG enforcement all work in the custom VPC.
- No per-VPC Docker network was created. ECS tasks join `floci_default` (the `FLOCI_SERVICES_ECS_DOCKER_NETWORK` setting).

## Teardown and rebuild
- The test resources were removed **without restarting Floci** (Step 4 lesson), and no ENIs were orphaned.
- `terraform destroy` → `18 destroyed`. Only the default VPC remains. 0 EIPs, 0 NAT gateways (`08-destroy.txt`).
- `terraform apply -auto-approve` again → `18 added` in 30 s (`09-reapply.txt`). The network is up for Step 6.
- The one ENI listed belongs to the NAT gateway. Real AWS creates one too.

## Memory (`docker-stats.txt`, during the functional test)
floci 81 MiB, floci-ui 61 MiB, ECR registry 8 MiB, db task 31 MiB, SG helper 2 MiB → about **185 MiB**.

## Floci vs real AWS (for the student chapter)
| Item | Real AWS | Floci 2.5.0 |
|---|---|---|
| Route tables | Decide where packets go | Stored and shown. They do not route packets |
| Internet gateway | Gives public subnets internet access | Stored. Containers reach the internet through Docker anyway |
| NAT gateway | Outbound-only internet for private subnets, about $0.045/hour plus data | Stored, `available`, free. Does not translate traffic. Not shown in the UI |
| Elastic IP | A real public IPv4 address | A placeholder from `203.0.113.0/24` (a documentation range) |
| Private subnet isolation | Nothing from the internet can reach it | Not modelled. Isolation comes only from security groups |

## Problems met
None during this step.
