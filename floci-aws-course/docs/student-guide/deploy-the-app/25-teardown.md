# Chapter 25: Tear it down; Floci vs AWS

Your folder: `labs/todo-app/envs/local`

## About this lab

**Purpose:** delete everything you built with one command, check it is really gone, and learn the safe order for stopping Floci. Then look back at what behaved like AWS and what didn't.

**What you'll be able to do by the end:**

- Destroy a whole environment with `terraform destroy`, and check the result with the CLI and the UI.
- Explain why the state bucket survives, and how to build everything again from the code.
- Stop and start Floci without leaving broken leftovers.
- Name the places where Floci 2.5.0 behaves differently from real AWS.

## 25.1 Destroy the app

On real AWS this is the step that stops the bill. Here it frees memory on your laptop.

```powershell
terraform destroy
```

Terraform lists every resource it will delete and asks for `yes`. Read the count first:

```
Plan: 0 to add, 0 to change, 71 to destroy.
...
module.database.aws_ecs_service.db: Destruction complete after 6s
module.frontend.aws_ecs_service.frontend: Destruction complete after 6s
module.backend.aws_ecs_service.backend: Destruction complete after 5s
...
module.network.aws_internet_gateway.this: Destruction complete after 0s
module.network.aws_vpc.this: Destruction complete after 0s
Destroy complete! Resources: 71 destroyed.
```

Terraform works out the order by itself: services before the load balancer, tasks before their security groups, subnets before the VPC. It's the reverse of the order it created them in.

**What you lose:** the todos and users. They lived on the EFS file system (chapter 21), and that is deleted too. The ECR repositories were made with `force_delete = true` (chapter 20), so their images go with them.

## 25.2 Check it is gone

```powershell
terraform state list
aws ecs list-clusters
aws ec2 describe-vpcs --filters Name=tag:Name,Values=todo-vpc --query "Vpcs[].VpcId"
aws ecr describe-repositories --query "repositories[].repositoryName"
aws s3 ls
aws s3 ls s3://floci-course-tfstate/envs/local/
curl.exe -s -o NUL -w "%{http_code}" -m 5 http://localhost:8080/
```

```
> terraform state list
(empty)
> aws ecs list-clusters
{
    "clusterArns": []
}
> aws ec2 describe-vpcs --filters Name=tag:Name,Values=todo-vpc --query "Vpcs[].VpcId"
[]
> aws ecr describe-repositories --query "repositories[].repositoryName"
[]
> aws s3 ls
2026-11-29 02:09:25 floci-course-tfstate
> aws s3 ls s3://floci-course-tfstate/envs/local/
2026-11-29 02:53:39        929 terraform.tfstate
> curl.exe -s -o NUL -w "%{http_code}" -m 5 http://localhost:8080/
000
```

- The state is empty, and the cluster, the VPC and the repositories are gone.
- `floci-course-tfstate` is still there. It's a separate Terraform project (bootstrap, chapter 14) with `prevent_destroy`, and it now holds an empty state file for `envs/local`.
- `000` from curl means nothing answered on port 8080: the load balancer is gone.

**UI:** **Compute** → ECS: no clusters. **Networking**: only the default VPC (`172.31.0.0/16`) and its `default` security group. **Storage**: only `floci-course-tfstate`.

## 25.3 Build it again

All of it is code, so you can bring the app back in a few minutes. The only catch is order: the services need their images in ECR, and the repositories are created by the same `apply`. So start the services with 0 tasks, push the images, then scale up:

```powershell
terraform apply "-var=backend_count=0" "-var=frontend_count=0"
```

```
Plan: 71 to add, 0 to change, 0 to destroy.
...
module.database.aws_efs_mount_target.db["db-b"]: Creation complete after 3s [id=fsmt-0aaae62986e44f33a]
module.database.aws_efs_mount_target.db["db-a"]: Creation complete after 3s [id=fsmt-1edb750406704f6cb]
module.database.aws_ecs_service.db: Creation complete after 13s [id=arn:aws:ecs:us-east-1:000000000000:service/todo/todo-db]
module.frontend.aws_ecs_service.frontend: Creation complete after 1s [id=arn:aws:ecs:us-east-1:000000000000:service/todo/todo-frontend]
module.backend.aws_ecs_service.backend: Creation complete after 1s [id=arn:aws:ecs:us-east-1:000000000000:service/todo/todo-backend]
...
Apply complete! Resources: 71 added, 0 changed, 0 destroyed.
```

Push the two images again, exactly as in chapter 20.5 (they are still on your laptop: `docker images "todo-*"`):

```powershell
$repos = terraform output -json ecr_repository_urls | ConvertFrom-Json
aws ecr get-login-password | docker login --username AWS --password-stdin localhost:4566
docker tag todo-backend:1.0.0 "$($repos.'todo-backend'):1.0.0"
docker push "$($repos.'todo-backend'):1.0.0"
docker tag todo-frontend:1.0.0 "$($repos.'todo-frontend'):1.0.0"
docker push "$($repos.'todo-frontend'):1.0.0"
```

Then a plain `apply` brings the services back to the counts in your code:

```powershell
terraform apply
```

```
Plan: 0 to add, 2 to change, 0 to destroy.
module.frontend.aws_ecs_service.frontend: Modifications complete after 6s [id=arn:aws:ecs:us-east-1:000000000000:service/todo/todo-frontend]
module.backend.aws_ecs_service.backend: Modifications complete after 6s [id=arn:aws:ecs:us-east-1:000000000000:service/todo/todo-backend]
Apply complete! Resources: 0 added, 2 changed, 0 destroyed.
```

Wait until both target groups say `healthy` (the check in 23.4; it takes about 20 seconds), then run the smoke test from chapter 23 (from the repository root) and open http://localhost:8080. The app is back, empty: a new database on a new file system.

```
Testing http://localhost:8080
Frontend
  [OK]   / serves the React app
  [OK]   /login serves the app too (SPA fallback)
  [OK]   /healthz answers ok
...
  [OK]   after log out the session is over (401)
All checks passed
```

## 25.4 Stopping and starting Floci

Floci runs each ECS task as a Docker container with its own network interface (ENI). If Floci stops while tasks are running, those ENIs are left behind. After a restart, the security groups they used can't be deleted (`DependencyViolation`), and `terraform destroy` fails.

**The rule: `terraform destroy` before you stop Floci.** No task may be running when Floci stops (the database service always runs 1 task, so scaling the app to 0 isn't enough).

| You want to | Do this |
|---|---|
| Stop for the day | `terraform destroy`, then stop Floci. Next time: start Floci, then 25.3. The state bucket survives a stop, because Floci keeps its data in a Docker volume |
| Start completely fresh | In the `floci` folder: `docker compose down -v`. **This deletes all Floci data**, including the state bucket. Then start Floci again and begin at chapter 14's bootstrap |

Stop and start Floci from the `floci` folder:

```powershell
docker compose stop
docker compose start
```

## 25.5 Floci vs AWS: what you saw in Part 2

Everything in Part 2 is standard Terraform and AWS: the same code runs on a real AWS account (with a real backend bucket and without the Floci-only settings). Floci 2.5.0 differs from AWS in these places:

| Area | On AWS | On Floci 2.5.0 | Chapter |
|---|---|---|---|
| Network ACLs | Enforced on every packet | Stored and shown by the CLI, **not enforced**. The UI has no NACL page | 16 |
| NAT gateway | Gives private subnets internet access | Created and routed; the UI has no NAT page | 15 |
| ALB → task security groups | "From sg-alb" rules match the load balancer | The load balancer connects from Floci's own address, so a **FLOCI ONLY** rule (`172.30.0.10/32`) lets it in | 19, 22 |
| Task → task security groups | Enforced | **Enforced**, including SG-to-SG rules. Proven with `sg-probe.ps1` | 23 |
| Security groups are stateful | Removing a rule doesn't cut open connections | The same | 23 |
| EC2 outbound rules | Enforced | **Enforced** | 24 |
| Inbound rules for traffic from EC2 | Match the instance's SG or IP | Never match: Floci sends EC2 traffic from a hidden address | 24 |
| Task IP addresses | One IP per task, in your subnet | ECS shows the subnet IP (`10.0.21.x`), while Cloud Map and the target group show the Docker IP (`172.30.0.x`) | 21, 23 |
| Container health checks | Run; failing tasks are replaced | Not run: health shows `UNKNOWN` | 21 |
| Task-role credentials | Delivered to the app | Not delivered (the app here doesn't need them) | 18, 23 |
| ECR | Lifecycle policies, scanning, real login | Immutable tags enforced; lifecycle and scanning never run; any login works | 20 |
| EC2 metadata (IMDS) | Gives the instance its role credentials | Not available | 24 |
| Load balancer with no targets | 503 | 503 | 22 |
| Cost | Every hour of NAT, ALB and Fargate costs money | Free | all |

## 25.6 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `DependencyViolation` deleting a security group | Floci was restarted with tasks running, and their ENIs were left behind | `docker compose down -v` (deletes all Floci data), then start again from chapter 14 |
| `Instance cannot be destroyed` in `bootstrap` | `prevent_destroy` protects the state bucket | That's on purpose. Leave the bucket |
| Services stay at 0 running tasks after 25.3 | The images weren't pushed, or have a different tag | Push them (20.5) and check `app_version` in `terraform.tfvars` |
| `Error acquiring the state lock` | An earlier command was stopped halfway and left its lock | Make sure no other `terraform` is running, then `terraform force-unlock <ID>` with the ID from the message |

That's Part 2: you built, deployed, tested and removed a three-tier app on AWS services, all from code. Back to the [Part 2 overview](README.md).
