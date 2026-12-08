# Steps 12-13, finding: the ALB cannot reach the tasks under the AWS-correct rules (2026-11-29)

Applied: 12 resources (ALB, 2 target groups, listener + /api/* rule, backend and frontend services, log
groups, JWT secret in SSM). Both services 1/1 RUNNING. The backend reached db.todo.local and ran its migrations.

Problem: target health stays `initial`, and every request to http://localhost:8080 times out after 10 s.
The ALB does NOT fail open successfully here (it did in Step 4, in the default VPC).

Cause (nft rules Floci wrote into the backend task's network namespace):
- ingress policy drop; `ip saddr 172.18.0.4 drop` (db task), `ip saddr 172.18.0.7 drop` (frontend task)
- The ALB proxy runs inside the Floci container (172.18.0.3 on floci_default). It is not a member of
  sg-alb, so "8000 from sg-alb" produces no accept rule at all.

Temporary CLI rules on sg-backend port 8000 (each removed again, final state = as applied):
| Rule added | ALB (Floci) -> backend | frontend task -> backend |
|---|---|---|
| none (only "from sg-alb") | BLOCKED | BLOCKED |
| 10.0.1.0/24 (public-a subnet) | BLOCKED | BLOCKED |
| 172.18.0.3/32 (the Floci container) | ALLOWED | BLOCKED |
| 0.0.0.0/0 | ALLOWED | ALLOWED |
