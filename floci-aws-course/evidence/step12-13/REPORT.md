# Steps 12-13: the todo app on Floci behind the ALB (2026-11-29)

Backend and frontend run as ECS Fargate services behind `todo-alb`, with Postgres from Step 11. Address: http://localhost:8080.

| Check | Result |
|---|---|
| First apply (12 resources: ALB, 2 target groups, listener, `/api/*` rule, 2 services, task definitions, log groups, JWT secret) | Applied (01-plan.txt, 02-apply.txt) |
| App through the ALB after the first apply | **Timed out.** "from sg-alb" never matches on Floci (03-alb-sg-finding.md) |
| Fix chosen by the instructor: option A, one "FLOCI ONLY" rule per tier from the Floci container's fixed address `172.30.0.10/32` | Applied: 2 added, 0 destroyed (04-apply-floci-only-rules.txt) |
| Floci moved to a fixed address (`floci/compose.yaml`) | Done with `down` (no `-v`): buckets, VPC, ECR images and database data kept |
| Target health | frontend and backend `healthy` |
| `scripts/smoke-test.ps1` through the ALB | 27 of 27 (05-smoke-test.txt) |
| Browser: sign up, log in, add a todo | Pass. Console: only the expected 401 from the "am I logged in?" check before login |
| Floci UI | ELB page lists `todo-alb` as active, internet-facing |
| `terraform plan` after all tests | No changes |

## Security groups proven both ways

Each check is a new TCP connection from inside the task (`nc` in the frontend task, Python in the backend task). Positive check that the tool itself works: frontend -> Floci:4566 ALLOWED.

| Connection | Rules as designed | `db_allow_backend=false` | Rule restored |
|---|---|---|---|
| ALB -> frontend:80 (`/healthz`) | 200 | 200 | 200 |
| ALB -> backend:8000 (`/api/health`) | 200 | 200 | 200 |
| frontend -> backend:8000 | BLOCKED | BLOCKED | BLOCKED |
| frontend -> db:5432 | BLOCKED | BLOCKED | BLOCKED |
| backend -> db:5432 | ALLOWED | **BLOCKED** (timeout) | ALLOWED |

The task firewalls (06-nft-rules.txt) show the rules as Floci applies them. In the backend task: drop for the db and frontend addresses, `ip saddr 172.30.0.10 tcp dport 8000 accept` (the Floci-only rule), policy drop for everything else.

## Findings
1. **Security groups are stateful (worth teaching).** With the backend -> db rule removed, NEW connections time out, but `/api/ready` still answered 200: the backend's database connection opened before the change stays up (`ct state established,related accept`). Real AWS does the same with tracked connections. To see the rule bite, restart the backend service, or test with a new connection as above.
2. Floci reconnected its ECR registry container to the new network by itself after the restart.
3. The 5 old "in-use" ENIs (10.0.22.10-14) are still there. They will block deleting sg-db at teardown.

## How the network change was made (for the course notes)
1. Scale `todo-frontend`, `todo-backend` and `todo-db` to 0 and wait until their containers are gone (a Floci restart with tasks running leaves orphan ENIs).
2. `docker compose stop`, then `docker network disconnect floci_default floci-aws-ecr-registry` (it is not a Compose container, and would block removing the network), then `docker compose down` and `docker compose up -d --wait`.
3. `terraform apply` puts the services back to 1.

New students start with the fixed address already in `compose.yaml`, so they never need these steps.
