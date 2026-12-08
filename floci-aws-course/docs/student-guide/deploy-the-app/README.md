# Part 2: Deploy the todo app on AWS (with Floci)

In Part 1 you learned Terraform on small, separate labs. In Part 2 you build the AWS home of a real application, the **todo app** (React frontend, FastAPI backend, PostgreSQL), one piece per chapter. In chapter 23 you open it in your browser at http://localhost:8080, sign up and add todos. Along the way you prove that the network rules really block what they should.

Everything runs on **Floci** on your laptop, in **Windows PowerShell**. You never go inside a container and you never change the app. Terraform and the AWS CLI do all the work, and the **Floci UI** (http://localhost:4500) shows you what you built.

## Before you start

1. Finish Part 1 ([Terraform basics](../terraform-basics/README.md)) and destroy its labs.
2. Floci and the Floci UI are running (Part 1, chapter 0).
3. Floci has the fixed address the load balancer needs (chapter 19 explains why):

   ```powershell
   docker inspect floci --format "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}"
   ```

   ```
   172.30.0.10
   ```

   If you see another address, your `floci\compose.yaml` is older than the course's. Get the current one, then recreate the container (your Floci data stays):

   ```powershell
   cd floci
   docker compose down
   docker compose up -d
   cd ..
   ```

4. Every new PowerShell window, in the repository root: `. .\floci\env.ps1`.

## Chapters

| # | Chapter | You learn | AWS services |
|---|---|---|---|
| 14 | [The project and its remote state](14-project-setup.md) | Architecture; folder layout (modules + environments); a protected state bucket | S3, STS |
| 15 | [The network](15-network.md) | VPC, 6 subnets in 2 zones, internet and NAT gateways, route tables; `for_each` over a map | VPC |
| 16 | [A network ACL for the database](16-nacl.md) | Stateless subnet firewalls; rule numbers; ephemeral ports | VPC |
| 17 | [A private bucket for uploads](17-storage.md) | Versioning, encryption, ownership, Block Public Access | S3 |
| 18 | [IAM roles for the containers](18-iam.md) | Trust policies vs permission policies; least privilege; testing a role | IAM, STS |
| 19 | [Security groups](19-security-groups.md) | One group per tier; SG-to-SG rules; the Floci-only load-balancer rule | VPC |
| 20 | [The image registry](20-ecr.md) | Private repositories, immutable tags, lifecycle policies; push the app's images | ECR |
| 21 | [The database on ECS](21-database.md) | Cluster, task definition, service; secrets that never reach the state; shared disk; private DNS | ECS, EFS, SSM, Cloud Map, CloudWatch Logs |
| 22 | [The load balancer](22-loadbalancer.md) | Listener, target groups, path rules, health checks | ELB |
| 23 | [The app goes live](23-services.md) | Backend and frontend services; smoke test; **prove the security groups both ways** | ECS |
| 24 | [Side lab: a virtual server (EC2)](24-ec2-lab.md) | Instances, AMIs, user data, Run Command without SSH; outbound rules | EC2, SSM |
| 25 | [Tear it down; Floci vs AWS](25-teardown.md) | Destroy and rebuild from code; stopping Floci safely; what differs from AWS | — |

Do the chapters in order: each one adds to the same project. Each starts with **About this lab**: its purpose, the AWS services it uses, and what you'll be able to do by the end.

## How the chapters work

- **Your folder is `labs\todo-app`.** You create every file yourself, following the chapters. You run `terraform` in `labs\todo-app\envs\local` (and once in `bootstrap`).
- Code is marked **New file** (create it), **Add to** (append to an existing file) or **Replace** (swap the block that starts with the same line). Chapter 14.2 explains them.
- After each `terraform apply`, the chapter shows the real output from the course's own run. Your IDs and times will differ; the counts and the results shouldn't.
- **The answer key** is `infra\`: the finished code, with the same layout. If something doesn't work, compare your file with the same file there.
- Each chapter ends with **Troubleshooting**: the errors students hit most often.

**Helper scripts** (in `scripts\`). Each one only calls the AWS CLI, and prints the commands it runs:

| Script | Chapter | What it does |
|---|---|---|
| `use-role.ps1` | 18 | Makes your PowerShell window act as an IAM role (temporary credentials), to test what the role may and may not do |
| `smoke-test.ps1` | 23, 25 | 27 checks of the running app through the load balancer |
| `sg-probe.ps1` | 23 | Starts a one-off task that wears one tier's security group and tries to connect to another tier: ALLOWED or BLOCKED |
| `ec2-lab-check.ps1` | 24 | Runs checks on the EC2 instance with SSM Run Command |

## Symbols

- **UI:** where to look in the Floci UI.
- **Try it:** a small change to make and watch.
- **Floci note:** where Floci 2.5.0 differs from real AWS. Chapter 25.5 collects them all.

## Pinned versions

Same as Part 1: Floci 2.5.0, Floci UI 0.8.0, Terraform 1.17.2, AWS provider 6.74.0, AWS CLI 2.42.4. The database image is `postgres:17.12-alpine`, and the app images are `todo-backend:1.0.0` and `todo-frontend:1.0.0`. See [versions.md](../../../versions.md).
