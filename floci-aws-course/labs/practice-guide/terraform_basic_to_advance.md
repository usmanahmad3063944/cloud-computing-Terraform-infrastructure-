# Terraform Step-by-Step Guide: From Zero to a Deployed Todo App on AWS

**Who this is for:** beginner students who have used Python, FastAPI and Docker before.
**Environment:** Terraform, the AWS CLI and Floci are already installed. All commands are for the Command Prompt (cmd).
**What you will build:** a 3-tier Todo app (React frontend, FastAPI backend, PostgreSQL) on AWS, first on **Floci** (a local AWS emulator), then on a **real AWS account**. The Terraform code is written once and reused for both.

---

## Part 0: Before You Start

### 0.1 Check your tools

```cmd
terraform -version
aws --version
docker ps
```

- `terraform -version` prints `Terraform v1.6` or higher.
- `aws --version` prints `aws-cli/2.x`.
- `docker ps` must run without error. If it fails, start Docker Desktop, wait until it shows "Engine running", and try again.

### 0.2 Save `.tftpl` files with LF line endings

The EC2 startup scripts run on Linux. With CRLF line endings they fail with errors such as `$'\r': command not found`.

In VS Code, click **CRLF** in the bottom-right corner, choose **LF**, and save. To make LF the default for all files, go to File → Preferences → Settings, search for `files.eol`, and set it to `\n`.

### 0.3 Folder layout

```cmd
cd %USERPROFILE%
mkdir terraform-class
cd terraform-class
mkdir 01-basics
mkdir 02-advanced
mkdir todo-infra
mkdir todo-infra\templates
```

Final layout:

```text
terraform-class\
├── 01-basics\            # Part 1 exercises
├── 02-advanced\          # Part 2 exercises
└── todo-infra\           # Parts 4 and 5: the real project
    ├── versions.tf
    ├── provider.tf
    ├── variables.tf
    ├── network.tf
    ├── security.tf
    ├── database.tf
    ├── compute.tf
    ├── outputs.tf
    ├── terraform.tfvars  # contains a password: never commit it
    └── templates\
        ├── backend.sh.tftpl
        └── frontend.sh.tftpl
```

### 0.4 Core ideas

- **Infrastructure as Code (IaC):** infrastructure is described in text files instead of being clicked together in a console. The files can be versioned, reviewed and reused.
- **Declarative:** you describe the end state ("there should be one VPC"). Terraform works out what to create, change or delete.
- **Provider:** a plugin that talks to one platform (AWS, Docker, local files).
- **State:** `terraform.tfstate`, the file where Terraform records what it has created.

---

## Part 1: Terraform Basics

### Lesson 1.1: Your first Terraform file (no cloud needed)

```cmd
cd 01-basics
mkdir lesson-1
cd lesson-1
notepad main.tf
```

Paste this into `main.tf`:

```hcl
terraform {
  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

resource "local_file" "pet" {
  filename = "${path.module}/pet.txt"
  content  = "Terraform created this file."
}
```

Run the four core commands in order:

```cmd
terraform init       # downloads the provider plugin into .terraform
terraform plan       # shows what WILL happen; changes nothing
terraform apply      # does it (type yes)
type pet.txt         # the file now exists
terraform destroy    # removes it again (type yes)
```

| Command | Purpose |
|---|---|
| `init` | Prepare the folder: download providers and modules |
| `plan` | Preview the changes. Always read it before apply |
| `apply` | Make the changes and record them in state |
| `destroy` | Delete everything Terraform manages in this folder |

> **Checkpoint:** after `apply`, a file `terraform.tfstate` appears. Open it in Notepad. This is Terraform's memory.

### Lesson 1.2: HCL: blocks and arguments

Terraform files use **HCL**. There are two building blocks:

- **Arguments** assign a value: `filename = "x.txt"`
- **Blocks** group arguments: `resource "local_file" "pet" { ... }`

Resource block shape:

```hcl
resource "<PROVIDER>_<TYPE>" "<LOCAL_NAME>" {
  argument = "value"
}
```

- `local_file`: provider `local`, type `file`
- `pet`: the name you use to refer to it, e.g. `local_file.pet.filename`

### Lesson 1.3: Variables

Create `variables.tf` in `01-basics\lesson-1`:

```hcl
variable "filename" {
  type    = string
  default = "pet.txt"
}

variable "environment" {
  type    = string
  default = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be dev, staging or prod."
  }
}
```

Use them with `var.<name>` in `main.tf`:

```hcl
resource "local_file" "pet" {
  filename = "${path.module}/${var.filename}"
  content  = "Environment: ${var.environment}"
}
```

Override values (the last one wins):
1. `default` in the variable block
2. A `terraform.tfvars` file: `environment = "staging"`
3. Command line: `terraform apply -var="environment=prod"`

To refresh state without changing resources, use `terraform apply -refresh-only`.

### Lesson 1.4: Outputs

```hcl
output "pet_path" {
  description = "Where the pet file was written"
  value       = local_file.pet.filename
}
```

```cmd
terraform apply
terraform output pet_path
```

Hide secrets in the terminal with `sensitive = true`. They are still stored in state:

```hcl
output "api_key" {
  value     = "abc123"
  sensitive = true
}
```

### Lesson 1.5: Random values and dependencies

Add the `random` provider. Terraform orders resources by their references, so you never number them.

```hcl
terraform {
  required_providers {
    local  = { source = "hashicorp/local",  version = "~> 2.5" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

resource "random_string" "suffix" {
  length  = 8
  special = false
  upper   = false
}

resource "local_file" "named" {
  filename = "${path.module}/app-${random_string.suffix.result}.txt"
  content  = "This file waits for the random string."
}
```

`local_file.named` references `random_string.suffix`, so Terraform creates the random string first.

---

## Part 2: Intermediate Terraform

### Lesson 2.1: Data types

```cmd
cd ..\..\02-advanced
mkdir types
cd types
notepad main.tf
```

```hcl
variable "servers" {
  type    = list(string)
  default = ["web", "api", "db"]
}

variable "tags" {
  type    = map(string)
  default = { team = "devops", env = "dev" }
}

variable "owner" {
  type = object({
    name  = string
    items = list(number)
  })
  default = {
    name  = "student"
    items = [1, 2, 3]
  }
}

output "first_server" { value = var.servers[0] }
output "team"         { value = var.tags["team"] }
output "owner_name"   { value = var.owner.name }
```

```cmd
terraform init
terraform apply -auto-approve
terraform output
```

| Type | Example | Access |
|---|---|---|
| `string` | `"hello"` | the value |
| `number`, `bool` | `3`, `true` | the value |
| `list(T)` | `["a","b"]` | `var.x[0]` |
| `map(T)` | `{ k = "v" }` | `var.x["k"]` |
| `set(T)` | `toset(["a","b"])` | unordered, unique |
| `object({...})` | `{ name = "x" }` | `var.x.name` |

Always give the element type, for example `map(string)` or `list(string)`.

### Lesson 2.2: `count` and `for_each`

**`count`** makes N copies. `count.index` tells them apart:

```hcl
resource "local_file" "web" {
  count    = 3
  filename = "${path.module}/web-${count.index}.txt"
  content  = "I am web server ${count.index}"
}
```

**`for_each`** makes one copy per item. Removing an item does not shift the others, so it is safer:

```hcl
resource "local_file" "server" {
  for_each = toset(["web", "api", "db"])
  filename = "${path.module}/${each.key}.txt"
  content  = "Server: ${each.key}"
}
```

**Rule of thumb:** `for_each` for named things (subnets, users). `count` for identical copies or on/off switches: `count = var.enabled ? 1 : 0`.

### Lesson 2.3: Locals and conditionals

```hcl
locals {
  name_prefix = "todo-${var.environment}"
  is_prod     = var.environment == "prod"
}

resource "local_file" "config" {
  filename = "${path.module}/${local.name_prefix}.conf"
  content  = local.is_prod ? "backups: on" : "backups: off"
}
```

### Lesson 2.4: Built-in functions

Try them without creating anything:

```cmd
terraform console
```

```text
> max(5, 12, 9)
12
> element(["a", "b", "c"], 1)
"b"
> lookup({a = "ay", b = "bee"}, "c", "what?")
"what?"
> join("-", ["todo", "dev"])
"todo-dev"
> format("%s-%03d", "web", 7)
"web-007"
> exit
```

Terraform has no user-defined functions. Use the built-in set.

### Lesson 2.5: Format and validate (run before every commit)

```cmd
terraform fmt -recursive     # fixes indentation and alignment
terraform validate           # checks syntax and references
terraform show               # readable view of the state
terraform state list         # resources Terraform manages
```

### Lesson 2.6: State: the most important concept

State maps your code to real objects. Without it, Terraform cannot know that `aws_instance.backend` is the EC2 instance with ID `i-0abc123`.

```cmd
terraform state list
terraform state show local_file.pet
```

| Command | What it does |
|---|---|
| `terraform state list` | Lists every tracked resource |
| `terraform state show <addr>` | Shows one resource's attributes |
| `terraform state mv <old> <new>` | Renames a resource without destroying it |
| `terraform state rm <addr>` | Stops tracking a resource. It is not deleted in the real world |
| `terraform state pull` / `push` | Download or upload the state. Use with care |
| `terraform force-unlock <LOCK_ID>` | Releases a stuck lock. Only if no one else is running Terraform |

**Security rule:** state can contain passwords, even when an output is marked sensitive. Never commit `terraform.tfstate`. Add this `.gitignore` in `todo-infra`:

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
crash.log
```

### Lesson 2.7: Remote state (optional, after Part 5)

When a team shares infrastructure, state lives in shared storage. An S3 backend with locking:

```hcl
terraform {
  backend "s3" {
    bucket       = "my-terraform-state-bucket"
    key          = "todo/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true   # stores the lock as a file in the bucket (Terraform 1.10+)
  }
}
```

Run `terraform init -migrate-state` after adding a backend. The bucket must exist first, so do this only on real AWS after Part 5 works.

### Lesson 2.8: Modules: reusable code

Structure:

```text
02-advanced\modules-demo\
├── main.tf
└── modules\
    └── files\
        ├── main.tf
        ├── variables.tf
        └── outputs.tf
```

`modules\files\variables.tf`:

```hcl
variable "prefix" { type = string }

variable "count_files" {
  type    = number
  default = 2
}
```

`modules\files\main.tf`:

```hcl
terraform {
  required_providers {
    local = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

resource "local_file" "f" {
  count    = var.count_files
  filename = "${path.root}/${var.prefix}-${count.index}.txt"
  content  = "from module"
}
```

`modules\files\outputs.tf`:

```hcl
output "paths" {
  value = local_file.f[*].filename
}
```

Root `main.tf`:

```hcl
module "files_dev" {
  source      = "./modules/files"
  prefix      = "dev"
  count_files = 3
}

output "dev_paths" {
  value = module.files_dev.paths
}
```

**Rule:** a module's inputs are its variables, and its outputs are the values it returns. Run `terraform init` again after adding a module.

### Lesson 2.9: Debugging

```cmd
set TF_LOG=DEBUG
set TF_LOG_PATH=terraform.log
terraform plan
set TF_LOG=
set TF_LOG_PATH=
```

Log levels: `TRACE`, `DEBUG`, `INFO`, `WARN`, `ERROR`. Use `TRACE` only when truly stuck, because it is very noisy.

### Lesson 2.10: Provisioners (know them, avoid them)

Provisioners run scripts on a resource after it is created (`local-exec`, `remote-exec`, `file`). Use them only as a last resort. Prefer `user_data` (used in Part 5), which is declarative and survives re-runs.

### Lesson 2.11: AWS credentials

Terraform and the AWS CLI read credentials from environment variables or from the `.aws\credentials` file in your user folder.

**Real AWS:**

```cmd
aws configure            # access key, secret key, region (us-east-1), output (json)
aws sts get-caller-identity
```

**Floci:** Floci does not check keys, so use dummy values:

```cmd
set AWS_ACCESS_KEY_ID=test
set AWS_SECRET_ACCESS_KEY=test
set AWS_DEFAULT_REGION=us-east-1
```

These values last only for the current Command Prompt window. Use one window for Floci and a separate window for real AWS, so you never mix them up.

Use `AdministratorAccess` only in a personal lab account that you delete after the course. Never use it in a company account. Least privilege is covered in the next course.

---

## Part 3: Floci Setup

Floci is an AWS emulator that runs in Docker. You can practise Terraform with no cloud bill.

### 3.1 Start Floci and find its port

Start Floci the way your instructor's class README describes, then check it is running:

```cmd
docker ps
```

Note the host port Floci publishes. You will use it in `provider.tf`.

> **Instructor note:** the template assumes `http://localhost:4566`. Confirm the real port and which services Floci emulates before class.

### 3.2 Smoke test with one S3 bucket

Create `todo-infra\versions.tf`:

```hcl
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
```

Create `todo-infra\provider.tf` for **Floci**:

```hcl
provider "aws" {
  region                      = var.region
  access_key                  = "test"   # Floci accepts dummy keys
  secret_key                  = "test"
  skip_credentials_validation = true     # do not ask real AWS to check keys
  skip_requesting_account_id  = true
  s3_use_path_style           = true     # needed for S3 on local emulators

  endpoints {
    ec2 = var.floci_endpoint
    rds = var.floci_endpoint
    s3  = var.floci_endpoint
    sts = var.floci_endpoint
    iam = var.floci_endpoint
  }
}
```

Create `todo-infra\variables.tf` with just these two variables for now. The full file comes in Part 4:

```hcl
variable "region" {
  type    = string
  default = "us-east-1"
}

variable "floci_endpoint" {
  type    = string
  default = "http://localhost:4566" # change to your Floci port
}
```

Create `todo-infra\smoke.tf`:

```hcl
resource "aws_s3_bucket" "smoke" {
  bucket = "todo-smoke-test-bucket-123"
}
```

Run it (set the Floci dummy keys from Lesson 2.11 first):

```cmd
cd %USERPROFILE%\terraform-class\todo-infra
terraform init
terraform apply -auto-approve
aws --endpoint-url http://localhost:4566 s3 ls
```

Use your own Floci port in the last command.

**Check:** the bucket appears in `s3 ls` and in the Floci UI. Then remove it:

```cmd
terraform destroy -auto-approve
del smoke.tf
```

---

## Part 4: Build the Todo App on Floci

### 4.1 Architecture

```text
                       Internet
                          │
        ┌─────────────────┴─────────────────┐
        │  VPC 10.0.0.0/16                  │
        │                                   │
        │  Public subnet 10.0.1.0/24        │
        │  ┌──────────────┐ ┌────────────┐  │
        │  │ Frontend EC2 │ │ Backend EC2│  │
        │  │ React :80    │─▶ FastAPI:8000│  │
        │  └──────────────┘ └─────┬──────┘  │
        │                         │ 5432    │
        │  Private subnets        ▼         │
        │  10.0.11.0/24, 10.0.12.0/24       │
        │  ┌──────────────────────────┐     │
        │  │ RDS PostgreSQL (private) │     │
        │  └──────────────────────────┘     │
        └───────────────────────────────────┘
```

| Who | Can reach | Port |
|---|---|---|
| Internet | Frontend | 80 |
| Internet | Backend (the browser calls the API directly) | 8000 |
| Your IP only | Frontend and backend (SSH) | 22 |
| Backend only | Database | 5432 |
| Internet | Database | nothing |

### 4.2 Files

Replace the smoke-test `variables.tf` with the full version below. Keep `provider.tf` and `versions.tf`. Create each file in `todo-infra`, using `notepad <name>` or VS Code.

#### `variables.tf`

```hcl
variable "region" {
  type    = string
  default = "us-east-1"
}

variable "floci_endpoint" {
  type    = string
  default = "http://localhost:4566" # change to your Floci port
}

variable "project" {
  type    = string
  default = "todo"
}

variable "az_a" {
  type    = string
  default = "us-east-1a"
}

variable "az_b" {
  type    = string
  default = "us-east-1b"
}

variable "ami_id" {
  type        = string
  description = "AMI for EC2. Floci accepts a dummy ID. Real AWS needs a real one (Part 5)."
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "frontend_image" {
  type        = string
  description = "Full GHCR image path, e.g. ghcr.io/saadirfan41/<frontend-image>:latest"
}

variable "frontend_container_port" {
  type    = number
  default = 80
}

variable "backend_image" {
  type        = string
  description = "Full GHCR image path, e.g. ghcr.io/saadirfan41/<backend-image>:latest"
}

variable "my_ip_cidr" {
  type        = string
  description = "Your public IP with /32, used for SSH. Find it at https://checkip.amazonaws.com"
}

variable "db_name" {
  type    = string
  default = "todo"
}

variable "db_username" {
  type    = string
  default = "todo_user"
}

variable "db_password" {
  type      = string
  sensitive = true

  validation {
    condition     = length(var.db_password) >= 8 && !can(regex("[/@\" ]", var.db_password))
    error_message = "db_password must be 8+ characters and must not contain / @ \" or spaces."
  }
}
```

#### `terraform.tfvars` (never commit)

```hcl
ami_id         = "ami-REPLACE-ME"            # Floci: any dummy value. AWS: see Part 5
frontend_image = "ghcr.io/saadirfan41/REPLACE-frontend:latest"
backend_image  = "ghcr.io/saadirfan41/REPLACE-backend:latest"
my_ip_cidr     = "203.0.113.10/32"           # replace with your IP
db_password    = "ChangeMe-Lab-123"
```

#### `network.tf`

```hcl
# VPC: your private network in AWS
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.project}-vpc" }
}

# Internet gateway: the VPC's door to the internet
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.project}-igw" }
}

# Subnets: slices of the VPC, each inside one Availability Zone
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = var.az_a
  map_public_ip_on_launch = true

  tags = { Name = "${var.project}-public" }
}

resource "aws_subnet" "private_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.11.0/24"
  availability_zone = var.az_a

  tags = { Name = "${var.project}-private-a" }
}

resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.12.0/24"
  availability_zone = var.az_b

  tags = { Name = "${var.project}-private-b" }
}

# Route table: "send 0.0.0.0/0 to the internet gateway"
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = { Name = "${var.project}-public-rt" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Network ACL: a stateless firewall at the subnet edge
resource "aws_network_acl" "public" {
  vpc_id     = aws_vpc.main.id
  subnet_ids = [aws_subnet.public.id]

  # Inbound
  ingress {
    rule_no    = 100
    protocol   = "tcp"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 80
    to_port    = 80
  }
  ingress {
    rule_no    = 110
    protocol   = "tcp"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 8000
    to_port    = 8000
  }
  ingress {
    rule_no    = 120
    protocol   = "tcp"
    action     = "allow"
    cidr_block = var.my_ip_cidr
    from_port  = 22
    to_port    = 22
  }
  # NACLs are stateless: replies need the ephemeral ports open too
  ingress {
    rule_no    = 130
    protocol   = "tcp"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 1024
    to_port    = 65535
  }

  # Outbound: allow everything (needed to pull images from GHCR)
  egress {
    rule_no    = 100
    protocol   = "-1"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 0
    to_port    = 0
  }

  tags = { Name = "${var.project}-public-nacl" }
}
```

#### `security.tf`

Security groups are stateful, and they reference each other by ID rather than by IP.

```hcl
resource "aws_security_group" "frontend" {
  name        = "${var.project}-frontend-sg"
  description = "Public web frontend"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP from anywhere"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH from my IP only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-frontend-sg" }
}

resource "aws_security_group" "backend" {
  name        = "${var.project}-backend-sg"
  description = "FastAPI backend"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "API port: the browser calls it directly"
    from_port   = 8000
    to_port     = 8000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH from my IP only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.project}-backend-sg" }
}

resource "aws_security_group" "db" {
  name        = "${var.project}-db-sg"
  description = "PostgreSQL: backend only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "Postgres from backend SG only"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.backend.id]
  }

  tags = { Name = "${var.project}-db-sg" }
}
```

#### `database.tf`

```hcl
resource "aws_db_subnet_group" "db" {
  name       = "${var.project}-db-subnets"
  subnet_ids = [aws_subnet.private_a.id, aws_subnet.private_b.id]

  tags = { Name = "${var.project}-db-subnets" }
}

resource "aws_db_instance" "postgres" {
  identifier             = "${var.project}-db"
  engine                 = "postgres"
  engine_version         = "16"        # confirm the version Floci/AWS accepts
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  db_name                = var.db_name
  username               = var.db_username
  password               = var.db_password
  db_subnet_group_name   = aws_db_subnet_group.db.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  skip_final_snapshot    = true        # lab only: a real database keeps a final snapshot

  tags = { Name = "${var.project}-db" }
}
```

#### `compute.tf`

```hcl
resource "aws_instance" "backend" {
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.backend.id]
  user_data_replace_on_change = true

  user_data = templatefile("${path.module}/templates/backend.sh.tftpl", {
    backend_image = var.backend_image
    db_host       = aws_db_instance.postgres.address
    db_port       = aws_db_instance.postgres.port
    db_name       = var.db_name
    db_username   = var.db_username
    db_password   = var.db_password
  })

  tags = { Name = "${var.project}-backend" }
}

resource "aws_instance" "frontend" {
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.frontend.id]
  user_data_replace_on_change = true

  user_data = templatefile("${path.module}/templates/frontend.sh.tftpl", {
    frontend_image          = var.frontend_image
    frontend_container_port = var.frontend_container_port
    backend_ip              = aws_instance.backend.public_ip
  })

  tags = { Name = "${var.project}-frontend" }
}
```

#### `templates\backend.sh.tftpl`

Save with LF line endings (see 0.2).

```bash
#!/bin/bash
set -euxo pipefail

dnf install -y docker
systemctl enable --now docker

docker pull ${backend_image}
docker run -d --name todo-backend --restart unless-stopped \
  -p 8000:8000 \
  -e DATABASE_URL="postgresql://${db_username}:${db_password}@${db_host}:${db_port}/${db_name}" \
  ${backend_image}
```

#### `templates\frontend.sh.tftpl`

Save with LF line endings (see 0.2).

```bash
#!/bin/bash
set -euxo pipefail

dnf install -y docker
systemctl enable --now docker

docker pull ${frontend_image}
docker run -d --name todo-frontend --restart unless-stopped \
  -p 80:${frontend_container_port} \
  -e API_BASE_URL="http://${backend_ip}:8000" \
  ${frontend_image}
```

#### `outputs.tf`

```hcl
output "frontend_url" {
  description = "Open this in your browser"
  value       = "http://${aws_instance.frontend.public_ip}"
}

output "backend_url" {
  description = "API docs are at /docs"
  value       = "http://${aws_instance.backend.public_ip}:8000"
}

output "db_host" {
  value = aws_db_instance.postgres.address
}

output "db_port" {
  value = aws_db_instance.postgres.port
}
```

> **Confirm with the image READMEs before applying (instructor task):**
> 1. The frontend's variable for the backend URL (this guide uses `API_BASE_URL`). If the React app reads it at build time, the image must be built for this backend address.
> 2. The frontend's container port (this guide assumes `80`).
> 3. The backend's database variable (this guide uses `DATABASE_URL`) and its port (`8000`).

### 4.3 Run it on Floci

```cmd
cd %USERPROFILE%\terraform-class\todo-infra
terraform fmt -recursive
terraform validate
terraform init
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

Read the plan before you apply it. You should see about 20 resources: 1 VPC, 1 internet gateway, 3 subnets, 1 route table, 1 association, 1 NACL, 3 security groups, 1 DB subnet group, 1 RDS instance and 2 EC2 instances.

### 4.4 Verify on Floci

1. **Infrastructure:** open the Floci UI and confirm the VPC, subnets, security groups and RDS instance exist.
2. **Database:** take `db_host` and `db_port` from `terraform output`, then test with a Postgres container:

   ```cmd
   docker run --rm -it postgres:16 psql "postgresql://todo_user:ChangeMe-Lab-123@<db_host>:<db_port>/todo" -c "select 1;"
   ```

3. **App:** Floci's EC2 is an API emulator. It may not run `user_data` or real containers. If your instances don't run the app, run the same images locally against the Floci database:

   ```cmd
   docker run -d -p 8000:8000 -e DATABASE_URL="postgresql://todo_user:ChangeMe-Lab-123@<db_host>:<db_port>/todo" <BACKEND_IMAGE>
   docker run -d -p 8080:80 -e API_BASE_URL="http://host.docker.internal:8000" <FRONTEND_IMAGE>
   ```

   Open `http://localhost:8080`, add a todo, then open `http://localhost:8000/docs`.

   Containers reach your machine at `host.docker.internal`. If Floci returns a Docker-internal hostname for the database, use that name instead.

**Checkpoint:** you can explain which Terraform block created each resource and where to see it in the Floci UI.

### 4.5 Clean up Floci

```cmd
terraform destroy -auto-approve
```

Confirm in the Floci UI that nothing is left. Keep the code: Part 5 uses the same files.

---

## Part 5: Deploy to Real AWS

> **Cost warning:** `t3.micro` and `db.t3.micro` are usually free-tier eligible for a new account, but limits change. Create a $5 monthly budget alert first: AWS console → Billing and Cost Management → Budgets → Create budget → Monthly cost budget. Run `terraform destroy` after each lab session.

### 5.1 One-time AWS setup

1. **Create a lab IAM user** (not the root account). In the AWS console: IAM → Users → Create user, and name it `terraform-lab`. Attach `AdministratorAccess` for this lab only, and delete the user after the course. Console screens change over time, so follow the current prompts. Create an access key for CLI use and store it safely.

2. **Configure the CLI:**

   ```cmd
   aws configure
   aws sts get-caller-identity
   ```

   The second command prints your account and the lab user's ARN.

3. **Get a real Amazon Linux 2023 AMI** for your region:

   ```cmd
   aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 --query "Parameter.Value" --output text
   ```

   Put the `ami-…` value into `terraform.tfvars`.

4. **Make the two GHCR packages public** (simplest for a class). On GitHub: your profile → Packages → open each package → Package settings → Change visibility → Public. Private packages need a login step in the startup script, which is covered later.

### 5.2 Switch the provider to real AWS

Replace `provider.tf` with the real version. There are no endpoints and no dummy keys, because Terraform uses your `aws configure` credentials:

```hcl
provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}
```

`floci_endpoint` is no longer used. Leave it or delete it.

Before this step, clear the Floci dummy keys from your window (or open a new Command Prompt), then confirm the real account is active:

```cmd
set AWS_ACCESS_KEY_ID=
set AWS_SECRET_ACCESS_KEY=
aws sts get-caller-identity
```

### 5.3 Apply

```cmd
cd %USERPROFILE%\terraform-class\todo-infra
terraform fmt -recursive
terraform validate
terraform init -upgrade
terraform plan -out=tfplan
terraform apply tfplan
terraform output
```

RDS takes about 5 to 10 minutes to create.

### 5.4 Verify on real AWS

1. **Backend:** open `backend_url/docs` in your browser.
2. **Frontend:** open `frontend_url`, add a todo, and refresh the page. It should still be there.
3. **Database is private:** from your laptop this must fail:

   ```cmd
   curl -v --connect-timeout 5 telnet://<db_host>:5432
   ```

   A timeout or "Failed to connect" is the correct result. Only the backend can reach the database.

4. **SSH into the backend** (only from your IP). This needs a key pair created in EC2, with the `.pem` file saved in your `todo-infra` folder. Do not commit the `.pem` file.

   ```cmd
   ssh -i todo-lab.pem ec2-user@<backend-public-ip>
   sudo docker ps
   sudo docker logs todo-backend --tail 50
   ```

   If you did not create a key pair, read the output in the EC2 console under "Get system log" instead.

### 5.5 Explain it back

Before destroying, each student writes three sentences:
1. Why is the database in a private subnet?
2. What would break if the NACL didn't allow ephemeral ports?
3. Why do security groups reference each other by ID instead of IP?

### 5.6 Destroy (required)

```cmd
terraform destroy -auto-approve
```

Then check the EC2, RDS and VPC pages in the console. RDS can leave snapshots or other objects behind, so delete anything left over manually.

---

## Part 6: Bonus Challenges

| Level | Challenge |
|---|---|
| Easy | Add `Name` and `Owner` tags to every resource using `locals` and `default_tags`. |
| Easy | Add an S3 bucket for uploads with `aws_s3_bucket` and output its name. |
| Medium | Move `network.tf` into `modules\network` with inputs for CIDRs and outputs for subnet IDs. |
| Medium | Replace the hard-coded `db_password` with a value from AWS Secrets Manager. |
| Hard | Store the state in S3 with `use_lockfile = true` (Lesson 2.7). |
| Hard | Replace the frontend EC2 instance with an Application Load Balancer and target group. |

---

## Appendix A: Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `docker ps` fails | Docker Desktop not running | Start Docker Desktop and wait for "Engine running" |
| `$'\r': command not found` on EC2 | `.tftpl` saved with CRLF | Set the file to LF (Section 0.2), then apply again |
| `No valid credential sources found` | AWS keys missing | `aws configure` for real AWS, or set the dummy keys for Floci |
| Terraform talks to real AWS during Floci work | Real credentials or endpoints mixed up | Check `provider.tf` and `AWS_ACCESS_KEY_ID` in this window |
| `Error acquiring the state lock` | Interrupted earlier run | Confirm nobody else runs Terraform, then `terraform force-unlock <LOCK_ID>` |
| Plan shows changes you didn't make | Resource edited in the console | Run `terraform plan` to see drift; `apply` to correct it, or `terraform import` |
| `db_password` validation error | Contains `/`, `@`, `"` or a space | Choose another password |
| Browser can't reach the frontend | Security group or NACL blocks port 80 | Check both the security group and the public NACL |
| Frontend loads, add-todo fails | Wrong backend URL in the frontend image | Confirm the variable name in the image README |
| RDS creation takes long | Normal | Wait 5 to 10 minutes |
| `destroy` fails on subnet or VPC | Something still attached (ENI, RDS) | Delete the leftover in the console, then run `destroy` again |
| `ssh` command not found | OpenSSH client not installed | Install the OpenSSH client from optional features |

## Appendix B: Instructor checklist

- [ ] Exact GHCR image names and tags for the frontend and backend.
- [ ] The frontend's backend-URL variable, and whether it is read at build time or run time.
- [ ] Container ports for both images.
- [ ] The backend's database variable name (`DATABASE_URL` assumed).
- [ ] The Floci endpoint port, and which services Floci emulates (EC2, RDS, S3, IAM, STS).
- [ ] Whether Floci's EC2 runs `user_data`. If not, use the local `docker run` fallback in 4.4.
- [ ] A current Amazon Linux 2023 AMI ID for your region, and the RDS Postgres version it accepts.
- [ ] Every step tested end to end before it reaches students.

---

## Quick Reference

```cmd
terraform init
terraform fmt -recursive
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
terraform output
terraform state list
terraform destroy
```