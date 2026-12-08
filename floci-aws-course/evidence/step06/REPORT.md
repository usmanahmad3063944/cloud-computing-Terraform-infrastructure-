# Step 06 — Network ACLs

**Date:** 2026-11-26
**Status:** PASS with limitation. Terraform creates, changes and stores the NACL correctly, but **Floci does not enforce NACLs** (as its docs say), and **Floci UI has no NACL page**.
**Versions:** Terraform 1.17.2, AWS provider 6.74.0, Floci 2.5.0, Floci UI 0.8.0, AWS CLI 2.42.4

## Goal
Protect the database subnets (`db-a`, `db-b`) with a network ACL. Only Postgres (TCP 5432) from the app subnets is allowed in, and only the replies to those connections are allowed out.

## Why
- A NACL is a second, subnet-wide layer of defence under the security groups.
- It is **stateless**, so return traffic needs its own rule. It has **numbered allow and deny rules**, and the first rule that matches wins.
- Students need to see how this differs from a security group, even though Floci can't enforce it.

## Docs checked (2026-11-26)
- Floci EC2: https://floci.io/floci/services/ec2/
  - CreateNetworkAcl, CreateNetworkAclEntry / Replace / Delete and ReplaceNetworkAclAssociation are supported.
  - SG enforcement "does not emulate VPC routing, NACLs, NAT gateways, or peering".
- AWS provider 6.74.0 `aws_network_acl`: inline `ingress`/`egress` blocks plus `subnet_ids`. Don't mix inline rules with `aws_network_acl_rule` resources on the same NACL.

## Files
| File | Change |
|---|---|
| `infra/modules/network/nacl.tf` (new) | `aws_network_acl.db`, attached to the db subnets. Rules are built from the app subnet CIDRs. There is a comment block on NACL vs security group |
| `infra/modules/network/variables.tf`, `infra/envs/local/variables.tf` | `nacl_db_deny_test` (bool, default `false`): a test switch that adds DENY rules 50/51 |
| `outputs.tf` (module + env) | `db_nacl_id` |

## Rules created
| Direction | # | Action | Protocol / ports | CIDR | Purpose |
|---|---|---|---|---|---|
| in | 100 | allow | TCP 5432 | 10.0.11.0/24 (app-a) | backend → Postgres |
| in | 101 | allow | TCP 5432 | 10.0.12.0/24 (app-b) | backend → Postgres |
| out | 100 | allow | TCP 1024-65535 | 10.0.11.0/24 | replies to app-a (ephemeral ports) |
| out | 101 | allow | TCP 1024-65535 | 10.0.12.0/24 | replies to app-b |
| in/out | * (32767) | deny | all | 0.0.0.0/0 | built in: everything else |
| in | 50, 51 | deny | TCP 5432 | app-a, app-b | **only** when `nacl_db_deny_test=true` |

## Commands and results
1. `terraform validate` → Success. `terraform plan "-out=step06.tfplan"` → `1 to add` (`01-plan.txt`).
2. `terraform apply step06.tfplan` → `1 added` (`02-apply.txt`). The debug log shows 11 requests, all to `localhost:4566`.
3. Second plan → `No changes`.
4. CLI (`03-cli-checks.txt`):
   - `aws ec2 describe-network-acls --network-acl-ids <id>` → `todo-nacl-db`, not default, attached to `todo-db-a` and `todo-db-b`, with the rules above.
   - The VPC's default NACL keeps the other 4 subnets.

## Check in Floci UI
❌ **No NACL page.** The Networking page lists SGs, key pairs, VPCs, subnets, IGWs, route tables and EIPs, but not NACLs. The global search for "network acl" → "No matching services" (`04-ui-no-nacl-page.jpg`). Students check NACLs with the CLI:
```powershell
aws ec2 describe-network-acls --filters "Name=tag:Name,Values=todo-nacl-db" --query "NetworkAcls[0].Entries"
```

## Functional test (`05-functional-nacl-test.txt`)
Setup (temporary CLI resources, removed afterwards):
- Postgres ECS service in `db-a`, found by its Cloud Map name `db.todo.local`.
- Its SG allows 5432 from SG `step06-backend`. Every probe used `step06-backend`, so the **SG always allows**, and only the NACL could block.

| Case | Probe ENI | Real AWS would | Floci result |
|---|---|---|---|
| A. NACL allows app subnets, probe in `app-a` | 10.0.11.10 | ALLOW | ALLOWED 4/4 ✅ |
| B. Probe in `public-a` (no NACL rule, so the `*` deny applies) | 10.0.1.11 | **BLOCK** | ALLOWED 4/4 ❌ not enforced |
| C. `terraform apply "-var=nacl_db_deny_test=true"` (rules 50/51 DENY 5432 from the app subnets), probe in `app-a` | 10.0.11.11 | **BLOCK** | ALLOWED 4/4 ❌ not enforced |

- In case C, Terraform showed `~ update in-place` with `rule_no = 50` and `51`, and the CLI listed the deny rules before the allows. So the rules were stored correctly but not applied to traffic.
- `terraform apply` without the variable removed the deny rules again → `No changes` afterwards.
- **Contrast for students:** in Steps 4 and 5 the same probe was **BLOCKED** by a security group. On Floci, security groups are the only layer that really filters traffic.

## Section 6A matrix row
| Control | Allowed test | Blocked test | Enforced on Floci | Real AWS |
|---|---|---|---|---|
| nacl-db | ✅ backend subnet reaches Postgres | Deny 5432 from app subnets → still connects | **No** (docs + test) | Connection times out. NACL denies are silent drops |

## Cleanup
The test ECS service, cluster, task definitions, Cloud Map namespace, 2 SGs and log groups were deleted without restarting Floci. No containers or ENIs are left, except the NAT gateway's ENI. `terraform plan` → `No changes`. The network (Step 5) and NACL stay up for Step 7.

## Floci vs real AWS (for the student chapter)
- **Real AWS:** NACL rules are checked in number order for every packet entering or leaving the subnet. Because NACLs are stateless, forgetting the ephemeral-port egress rule breaks every connection, a classic exam and real-life mistake.
- **Floci:** the rules are saved, validated and returned by the API, so students can practise writing them with Terraform. They aren't applied to traffic, so a mistake won't show. The guide must say so clearly.

## Problems met
| Problem | Cause | Fix |
|---|---|---|
| `aws ec2 describe-network-acls --filters Name=vpc-id,Values=(terraform output -raw vpc_id)` → `Error parsing parameter '--filters'` | PowerShell passes the `( … )` result as a separate argument | Store it first (`$vpc = terraform output -raw vpc_id`), then use `--filters "Name=vpc-id,Values=$vpc"` |
