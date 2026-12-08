# Chapter 21: The database on ECS

Your folder: `labs/todo-app` → new modules `modules/cluster` and `modules/database`

## About this lab

**Purpose:** run your first container on AWS: PostgreSQL, the todo app's database. Along the way you meet most of what every ECS service needs: a **cluster**, a **task definition**, a **service**, **logs**, a **secret** that never appears in your code or state, a **disk** that outlives the container, and a **DNS name** other services can find it by.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **ECS** | **Elastic Container Service** | Runs containers for you. | Runs Postgres. |
| **Cluster** | | A named group of tasks and services. | `todo`. |
| **Fargate** | | ECS without servers: you say how much CPU and memory a task needs, AWS finds room for it. | All our tasks. |
| **Task definition** | | The recipe for a task: image, CPU, memory, ports, environment, secrets, volumes, logs. Each change makes a new **revision** (`todo-db:1`, `:2`...). | `todo-db`. |
| **Task** | | One running copy of a task definition (one or more containers). | One Postgres task. |
| **Service** | | Keeps N tasks running: replaces any that stop, rolls out new revisions. | `todo-db`, always exactly 1 task. |
| **awsvpc** | | Network mode where each task gets its own network interface (**ENI**) and IP in your subnet, so security groups apply to the task itself. | `sg-db` on the database task. |
| **EFS** | **Elastic File System** | A network disk (NFS) that many tasks can mount. Files stay when tasks stop. | Postgres's data files. |
| **SSM Parameter Store SecureString** | **Systems Manager** | An encrypted setting (chapter 7). ECS can put it into a container's environment at start-up. | The database password, `/todo/db/password`. |
| **Secrets Manager** | | AWS's secret store. Here we only use its **random password generator**. | Makes a 32-character password. |
| **Cloud Map** | | Service discovery: gives each task of a service a DNS name in a private zone. | `db.todo.local` always points at the current database task. |
| **CloudWatch Logs** | | Collects what containers print (chapter 3). | Log group `/todo/db`. |

**What you build:** the cluster and the `todo.local` namespace (2 resources), then the database: password, file system, 2 mount targets, log group, task definition, Cloud Map service and ECS service (8 resources).

**What you'll be able to do by the end:**

- Write a task definition and a service for Fargate, and read their status with the CLI and the UI.
- Give a container a secret without the secret ever being in code, in the task definition or in the Terraform state (`ephemeral` + write-only `value_wo`).
- Give a container persistent storage with EFS.
- Find a service by DNS name with Cloud Map.

## 21.1 How it fits together

```
Terraform ──ephemeral random password──▶ SSM /todo/db/password (SecureString)
                                               │ read by ECS at task start (execution role)
ECS service todo-db ──runs──▶ task (Postgres 17) ──mounts──▶ EFS ──mount targets in db-a, db-b (sg-efs)
                                 │  ENI in db-a, sg-db
                                 ├── registers as db.todo.local (Cloud Map)
                                 └── prints logs ──▶ CloudWatch Logs /todo/db
```

**Why run Postgres yourself, and not Amazon RDS?** On real AWS you would usually choose **RDS** (Relational Database Service): AWS runs the database, backs it up and patches it. We run it as a container to see the building blocks up close: volumes, secrets, service discovery. They're the same blocks your own services use.

## 21.2 The cluster module

```powershell
New-Item -ItemType Directory ..\..\modules\cluster, ..\..\modules\database -Force | Out-Null
```

**New file** `modules/cluster/main.tf`:

```hcl
# Cluster module: the ECS cluster all app tasks run in, and the private DNS namespace they use to
# find each other (todo.local).
# An ECS cluster is only a named group of tasks and services. With Fargate there are no servers to manage.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "vpc_id" {
  description = "VPC the private DNS namespace belongs to. Only that VPC can resolve its names."
  type        = string
}

variable "namespace" {
  description = "Private DNS domain for service discovery, e.g. todo.local"
  type        = string
}

resource "aws_ecs_cluster" "this" {
  name = var.name
  tags = { Name = var.name }
}

# Cloud Map private DNS namespace. Each ECS service that registers here gets a DNS name such as
# db.todo.local that always points to its current task(s), even after a task is replaced and its IP changes.
# AWS (and Floci) back it with a private Route 53 hosted zone, which you can see in the UI.
resource "aws_service_discovery_private_dns_namespace" "this" {
  name        = var.namespace
  description = "Service discovery for the ${var.name} app"
  vpc         = var.vpc_id
  tags        = { Name = var.namespace }
}

output "cluster_arn" {
  description = "ARN of the ECS cluster"
  value       = aws_ecs_cluster.this.arn
}

output "cluster_name" {
  description = "Name of the ECS cluster"
  value       = aws_ecs_cluster.this.name
}

output "namespace_id" {
  description = "ID of the Cloud Map namespace (services register here)"
  value       = aws_service_discovery_private_dns_namespace.this.id
}

output "namespace_name" {
  description = "DNS domain of the namespace"
  value       = aws_service_discovery_private_dns_namespace.this.name
}
```

## 21.3 The database module

This is the biggest file so far. Read it section by section; each `# ----` line starts a new part.

**New file** `modules/database/main.tf`:

```hcl
# Database module: PostgreSQL as an ECS service.
#   - The password is generated by AWS, stored in SSM Parameter Store as a SecureString, and handed to
#     the container by ECS at start-up. It is never written in code, in the task definition or in the
#     Terraform state.
#   - The data lives on an EFS file system, so it survives when the task is stopped or replaced.
#   - Cloud Map gives the task a stable DNS name: db.todo.local.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "cluster_arn" {
  description = "ECS cluster that runs the database service"
  type        = string
}

variable "namespace_id" {
  description = "Cloud Map namespace where the database registers its DNS name"
  type        = string
}

variable "namespace_name" {
  description = "DNS domain of that namespace, e.g. todo.local"
  type        = string
}

variable "subnet_ids" {
  description = "Private database subnets, one per Availability Zone: { db-a = <subnet ID>, db-b = <subnet ID> }"
  type        = map(string)
}

variable "db_security_group_id" {
  description = "Security group of the database task (sg-db)"
  type        = string
}

variable "efs_security_group_id" {
  description = "Security group of the EFS mount targets (sg-efs)"
  type        = string
}

variable "execution_role_arn" {
  description = "Task execution role: ECS uses it to pull the image, write logs and read the password"
  type        = string
}

variable "image" {
  description = "Postgres container image, pinned to an exact version"
  type        = string
}

variable "db_name" {
  description = "Name of the database and of its owner (user)"
  type        = string
}

variable "password_version" {
  # Careful: Postgres reads POSTGRES_PASSWORD only when it creates a NEW database. With existing data on
  # EFS, changing the parameter alone does NOT change the database password.
  description = "Increase by 1 to store a NEW password in SSM. Only takes effect on a fresh (empty) database."
  type        = number
  default     = 1
}

variable "log_retention_days" {
  description = "Days to keep the database logs"
  type        = number
  default     = 7
}

data "aws_region" "current" {}

# ---------------------------------------------------------------- password
# Ask AWS Secrets Manager for a random password. "ephemeral" means Terraform uses the value during this
# run only and never saves it in the state file or the plan.
ephemeral "aws_secretsmanager_random_password" "db" {
  password_length = 32
  # Letters and digits only, so the password can be placed in a connection URL without escaping.
  exclude_punctuation = true
}

# Store the password as a SecureString (encrypted with KMS, key alias/aws/ssm).
# value_wo is "write-only": Terraform sends it to AWS but never stores it in state.
# Terraform only sends a new value when password_version changes.
resource "aws_ssm_parameter" "db_password" {
  name             = "/${var.name}/db/password"
  description      = "Postgres password for the ${var.db_name} user"
  type             = "SecureString"
  value_wo         = ephemeral.aws_secretsmanager_random_password.db.random_password
  value_wo_version = var.password_version
  tags             = { Name = "/${var.name}/db/password" }
}

# ---------------------------------------------------------------- storage (EFS)
# A network file system. Tasks come and go; the files stay here.
resource "aws_efs_file_system" "db" {
  creation_token = "${var.name}-db"
  # Encrypt the files at rest (the provider default is already true; written here so you see it).
  encrypted = true
  tags      = { Name = "${var.name}-db-data" }
}

# One mount target (an NFS endpoint) in each database subnet, protected by sg-efs.
resource "aws_efs_mount_target" "db" {
  for_each = var.subnet_ids

  file_system_id  = aws_efs_file_system.db.id
  subnet_id       = each.value
  security_groups = [var.efs_security_group_id]
}

# ---------------------------------------------------------------- logs
resource "aws_cloudwatch_log_group" "db" {
  name              = "/${var.name}/db"
  retention_in_days = var.log_retention_days
  tags              = { Name = "/${var.name}/db" }
}

# ---------------------------------------------------------------- task definition
resource "aws_ecs_task_definition" "db" {
  family                   = "${var.name}-db"
  requires_compatibilities = ["FARGATE"]
  # awsvpc: the task gets its own network interface, so security groups apply to the task itself.
  network_mode = "awsvpc"
  cpu          = 256 # 0.25 vCPU
  memory       = 512 # MiB
  # Used by ECS (not by Postgres) to pull the image, send logs and read the SSM password.
  execution_role_arn = var.execution_role_arn

  container_definitions = jsonencode([{
    name      = "db"
    image     = var.image
    essential = true
    portMappings = [{
      containerPort = 5432
      protocol      = "tcp"
    }]
    # Plain settings (not secret).
    environment = [
      { name = "POSTGRES_DB", value = var.db_name },
      { name = "POSTGRES_USER", value = var.db_name },
      # Keep the data in a sub-folder of the volume: Postgres refuses to start in a folder that
      # already contains other files (a new EFS root can contain lost+found).
      { name = "PGDATA", value = "/var/lib/postgresql/data/pgdata" },
    ]
    # Secret settings: ECS reads the SSM parameter at start-up and sets POSTGRES_PASSWORD.
    # The task definition only stores WHERE the value is (the parameter ARN), never the value.
    secrets = [
      { name = "POSTGRES_PASSWORD", valueFrom = aws_ssm_parameter.db_password.arn },
    ]
    mountPoints = [{
      sourceVolume  = "pgdata"
      containerPath = "/var/lib/postgresql/data"
    }]
    # ECS runs this command every 10 s. After 5 failures in a row the task is marked UNHEALTHY.
    healthCheck = {
      command     = ["CMD-SHELL", "pg_isready -U ${var.db_name} -d ${var.db_name}"]
      interval    = 10
      timeout     = 5
      retries     = 5
      startPeriod = 20
    }
    # Send the container's output to CloudWatch Logs (/todo/db).
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.db.name
        "awslogs-region"        = data.aws_region.current.region
        "awslogs-stream-prefix" = "db"
      }
    }
  }])

  volume {
    name = "pgdata"
    efs_volume_configuration {
      file_system_id = aws_efs_file_system.db.id
      root_directory = "/"
      # Encrypt the NFS traffic between the task and EFS.
      transit_encryption = "ENABLED"
    }
  }

  tags = { Name = "${var.name}-db" }
}

# ---------------------------------------------------------------- service discovery (db.todo.local)
resource "aws_service_discovery_service" "db" {
  name = "db"
  dns_config {
    namespace_id = var.namespace_id
    # An A record with the task's IP address. TTL 10 s: after a replacement, clients see the new IP quickly.
    dns_records {
      type = "A"
      ttl  = 10
    }
    routing_policy = "MULTIVALUE"
  }
  tags = { Name = "db" }
}

# ---------------------------------------------------------------- service
resource "aws_ecs_service" "db" {
  name            = "${var.name}-db"
  cluster         = var.cluster_arn
  task_definition = aws_ecs_task_definition.db.arn
  launch_type     = "FARGATE"
  # Exactly one database task: two Postgres processes must never write to the same files.
  desired_count = 1
  # On a new deployment, stop the old task BEFORE starting the new one (never two at once).
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100

  network_configuration {
    subnets          = values(var.subnet_ids)
    security_groups  = [var.db_security_group_id]
    assign_public_ip = false # private subnets only; nothing on the internet can reach it
  }

  # Register each running task as db.todo.local.
  service_registries {
    registry_arn = aws_service_discovery_service.db.arn
  }

  # Make `terraform apply` wait until the task is actually running.
  wait_for_steady_state = true

  # The data volume needs its mount targets before the first task starts.
  depends_on = [aws_efs_mount_target.db]

  tags = { Name = "${var.name}-db" }
}

# ---------------------------------------------------------------- outputs
output "db_host" {
  description = "DNS name the backend uses to reach Postgres"
  value       = "${aws_service_discovery_service.db.name}.${var.namespace_name}"
}

output "db_password_parameter_arn" {
  description = "ARN of the SSM parameter holding the password (for the backend's task definition)"
  value       = aws_ssm_parameter.db_password.arn
}

output "db_name" {
  description = "Database name (also the user name)"
  value       = var.db_name
}

output "efs_id" {
  description = "ID of the EFS file system with the database files"
  value       = aws_efs_file_system.db.id
}
```

The new ideas, in the order they appear:

- **`ephemeral`** is a third kind of block, next to `resource` and `data`. Its value exists only while Terraform runs and is **never** written to the state or a plan file. The password is generated by Secrets Manager on each run, but only used when it must be written.
- **`value_wo` + `value_wo_version`**: a **write-only** argument. Terraform sends the value to AWS and forgets it. Because it can't compare the old and new password, it only writes again when `value_wo_version` changes. That is how you rotate it: increase `db_password_version`.
- **`container_definitions = jsonencode([...])`**: ECS wants the container list as JSON. You write it as an HCL list of objects and `jsonencode` turns it into JSON (chapter 7).
- **`environment` vs `secrets`**: plain values go in `environment`. A secret goes in `secrets` as a **reference** (`valueFrom` = the parameter's ARN). ECS fetches the value with the **execution role** just before the container starts.
- **`for_each = var.subnet_ids`** uses a **map** whose keys (`db-a`, `db-b`) are written in your code. The values, the subnet IDs, aren't known until the subnets exist. `for_each` keys must be known at plan time, so a set of IDs (`toset(...)`) would fail on a fresh `apply` that creates the subnets in the same run (chapter 25 does that). With fixed keys, the values can wait. `values(var.subnet_ids)` turns the map back into a list for the service.
- **`wait_for_steady_state = true`** makes `terraform apply` wait until the task really runs, so "Apply complete" means the database is up.

## 21.4 Call the modules

**Add to** `envs/local/variables.tf`:

```hcl
variable "db_password_version" {
  description = "Increase by 1 to store a new database password (only used by a new, empty database)"
  type        = number
  default     = 1
}
```

**Add to** `envs/local/main.tf`:

```hcl
# Chapter 21: the ECS cluster and the private DNS namespace (todo.local) every app service uses.
module "cluster" {
  source = "../../modules/cluster"

  name      = var.name
  vpc_id    = module.network.vpc_id
  namespace = "${var.name}.local"
}

# Chapter 21: Postgres as an ECS service, data on EFS, password in SSM, reachable as db.todo.local.
module "database" {
  source = "../../modules/database"

  name                  = var.name
  cluster_arn           = module.cluster.cluster_arn
  namespace_id          = module.cluster.namespace_id
  namespace_name        = module.cluster.namespace_name
  subnet_ids            = { for k, id in module.network.subnet_ids : k => id if startswith(k, "db-") }
  db_security_group_id  = module.security.security_group_ids["db"]
  efs_security_group_id = module.security.security_group_ids["efs"]
  execution_role_arn    = module.security.task_execution_role_arn
  # Official Postgres image (Alpine variant), pinned to an exact version.
  image            = "public.ecr.aws/docker/library/postgres:17.12-alpine"
  db_name          = var.name
  password_version = var.db_password_version
}
```

`{ for k, id in module.network.subnet_ids : k => id if startswith(k, "db-") }` keeps only the db subnets from the chapter 15 map: `{ db-a = "subnet-...", db-b = "subnet-..." }`. The other modules get a **list** (`[for ... : id if ...]`), because they only pass the IDs on.

**Add to** `envs/local/outputs.tf`:

```hcl
output "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  value       = module.cluster.cluster_name
}

output "db_host" {
  description = "DNS name of the database inside the VPC"
  value       = module.database.db_host
}

output "db_password_parameter_arn" {
  description = "SSM parameter with the database password (the value is never shown by Terraform)"
  value       = module.database.db_password_parameter_arn
}

output "db_efs_id" {
  description = "EFS file system with the database files"
  value       = module.database.efs_id
}
```

## 21.5 Run it

```powershell
terraform init
terraform apply
```

```
  # module.cluster.aws_ecs_cluster.this will be created
  # module.cluster.aws_service_discovery_private_dns_namespace.this will be created
  # module.database.aws_cloudwatch_log_group.db will be created
  # module.database.aws_ecs_service.db will be created
  # module.database.aws_ecs_task_definition.db will be created
  # module.database.aws_efs_file_system.db will be created
  # module.database.aws_efs_mount_target.db["db-a"] will be created
  # module.database.aws_efs_mount_target.db["db-b"] will be created
  # module.database.aws_service_discovery_service.db will be created
  # module.database.aws_ssm_parameter.db_password will be created

Plan: 10 to add, 0 to change, 0 to destroy.
...
module.database.ephemeral.aws_secretsmanager_random_password.db: Opening complete after 0s
module.database.aws_ssm_parameter.db_password: Creation complete after 0s [id=/todo/db/password]
module.database.aws_efs_file_system.db: Creation complete after 2s [id=fs-2c1ce8a6686f4b629]
module.database.aws_ecs_task_definition.db: Creation complete after 0s [id=todo-db]
...
module.database.aws_ecs_service.db: Still creating... [00m10s elapsed]
module.database.aws_ecs_service.db: Creation complete after 13s [id=arn:aws:ecs:us-east-1:000000000000:service/todo/todo-db]
module.database.ephemeral.aws_secretsmanager_random_password.db: Closing complete after 0s

Apply complete! Resources: 10 added, 0 changed, 0 destroyed.
```

The service waits for the task (and the first run downloads the Postgres image), so this takes a little while.

## 21.6 Look at it

**The service and its task:**

```powershell
aws ecs describe-services --cluster todo --services todo-db --query "services[0].[status,desiredCount,runningCount,taskDefinition]" --output text
```

```
ACTIVE	1	1	arn:aws:ecs:us-east-1:000000000000:task-definition/todo-db:1
```

**UI:** **ECS** → cluster `todo` → service `todo-db`: 1 desired, 1 running. Open the task: its private IP in a db subnet, and its security group `todo-sg-db`.

**The logs:** **UI:** **CloudWatch Logs** → `/todo/db` → the newest stream. Or the CLI (`--since 10m` = the last ten minutes; the times are UTC). If it prints nothing, wait a few seconds and run it again: logs arrive with a small delay.

```powershell
aws logs tail /todo/db --since 10m | Select-String "ready to accept"
```

```
2026-11-28T21:29:14.456000+00:00 db/db/826baed48f5148d79f5af730747acc97 2026-11-28 21:29:14.453 UTC [1] LOG:  database system is ready to accept connections
```

**The secret is nowhere in plain text:**

```powershell
aws ecs describe-task-definition --task-definition todo-db --query "taskDefinition.containerDefinitions[0].secrets"
terraform state pull | Select-String '"value_wo"'
```

```
[
    {
        "name": "POSTGRES_PASSWORD",
        "valueFrom": "arn:aws:ssm:us-east-1:000000000000:parameter/todo/db/password"
    }
]

            "value_wo": null,
```

The task definition holds only **where** the password is (the ARN). In the state, `value_wo` is `null`. The only copy is in SSM, encrypted. (`terraform state pull` prints the whole state from the bucket.) **UI:** **Parameter Store** shows `/todo/db/password` as a **SecureString**, without the value.

**The DNS name:**

```powershell
$ns = aws servicediscovery list-namespaces --query "Namespaces[?Name=='todo.local'].Id" --output text
$svc = aws servicediscovery list-services --filters "Name=NAMESPACE_ID,Values=$ns" --query "Services[0].Id" --output text
aws servicediscovery list-instances --service-id $svc --query "Instances[].Attributes.AWS_INSTANCE_IPV4"
```

```
[
    "172.30.0.130"
]
```

That IP is what `db.todo.local` resolves to. The backend (chapter 23) uses the name, never the IP, because the IP changes every time the task is replaced. **UI:** **Route 53** shows the private hosted zone `todo.local`.

## 21.7 Try it: the data survives the task

Stop the running task, as if it had crashed:

```powershell
$task = aws ecs list-tasks --cluster todo --service-name todo-db --query "taskArns[0]" --output text
aws ecs stop-task --cluster todo --task $task --query "task.lastStatus" --output text
```

The **service** notices that it has 0 of 1 tasks and starts a new one within a few seconds. Watch it in the UI (refresh), or wait for it here:

```powershell
aws ecs wait services-stable --cluster todo --services todo-db
aws logs tail /todo/db --since 2m | Select-String "Skipping initialization|ready to accept"
```

```
2026-11-28T21:29:57.324000+00:00 db/db/84a2b0a6ac1a40199600aa9da459c311 PostgreSQL Database directory appears to contain a database; Skipping initialization
2026-11-28T21:29:57.548000+00:00 db/db/84a2b0a6ac1a40199600aa9da459c311 2026-11-28 21:29:57.546 UTC [1] LOG:  database system is ready to accept connections
```

`--since 2m` may also show the old task's lines; the part after `db/db/` is the task ID. `Skipping initialization`: the new task found the database files on EFS and reused them. Without EFS, every restart would start from an empty database.

**Floci notes:**

- The container `healthCheck` is stored but not run: the task's health stays `UNKNOWN`. On AWS it becomes `HEALTHY`.
- EFS is a local Docker volume on Floci, so `sg-efs` and `transit_encryption` are stored but have no effect.
- `db.todo.local` doesn't appear as a record in the Route 53 zone in the UI, but tasks inside Floci resolve it. Use `list-instances` as above. (`aws servicediscovery discover-instances` fails on Windows with Floci.)
- **Two addresses per task.** ECS shows the task's address in your subnet (e.g. `10.0.21.10` in `db-a`: `aws ecs describe-tasks ... attachments`). Floci really runs the container on its own Docker network, and Cloud Map returns that address (`172.30.0.x`). On AWS both are the same address in your subnet.
- Floci doesn't check that the execution role may read the SSM parameter. On AWS, without `ssm:GetParameters` the task would fail to start.

## 21.8 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `apply` waits for minutes on `aws_ecs_service.db` | The first run downloads the Postgres image | Wait. Check the task in the UI |
| Task `STOPPED` with `ResourceInitializationError` | ECS couldn't read the secret (wrong ARN) | Compare the ARN in the task definition with `terraform output db_password_parameter_arn` |
| Logs: `initdb: error: directory ... exists but is not empty` | `PGDATA` points at the volume's root | Keep `PGDATA=/var/lib/postgresql/data/pgdata` |
| `Error: Unsupported block type` on `ephemeral` | Terraform older than 1.10 | Use Terraform 1.17.2 |

Next: [Chapter 22: The load balancer](22-loadbalancer.md).
