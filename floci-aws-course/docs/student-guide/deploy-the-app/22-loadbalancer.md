# Chapter 22: The load balancer

Your folder: `labs/todo-app` → new module `modules/loadbalancer`

## About this lab

**Purpose:** the app needs **one** public address that sends web-page requests to the frontend and API requests to the backend, and that only sends them to tasks that are healthy. That is the job of an **Application Load Balancer**. You build it now, empty; chapter 23 puts the app's tasks behind it.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **ELB** | **Elastic Load Balancing** | AWS's load balancers. | |
| **ALB** | **Application Load Balancer** | A load balancer that understands HTTP, so it can route by **path** (`/api/*`) or host name. Lives in at least two public subnets (two AZs). | `todo-alb`, the app's only entrance. |
| **Listener** | | A port the ALB accepts connections on, with a **default action**. | HTTP on port 80. |
| **Listener rule** | | A condition (e.g. path `/api/*`) and an action, checked before the default. | `/api/*` → backend. |
| **Target group** | | The list of targets (task IPs) one kind of request goes to, plus a **health check**. ECS adds and removes tasks automatically. | `todo-tg-frontend` (port 80) and `todo-tg-backend` (port 8000). |
| **Health check** | | The ALB calls a page on every target every few seconds. Only targets that answer `200` get traffic. | `/healthz` (frontend), `/api/health` (backend). |

**What you build:** the ALB, 2 target groups, 1 listener and 1 rule (5 resources).

**What you'll be able to do by the end:**

- Explain listener → rules → target groups → targets.
- Route by path with a listener rule.
- Configure health checks, and read target health.
- Explain why a load balancer needs subnets in two Availability Zones.

## 22.1 How a request travels

```
browser ──GET /api/todos──▶ ALB :80 ── listener ── rule "/api/*"? yes ──▶ todo-tg-backend  ──▶ a healthy backend task :8000
browser ──GET /login─────▶ ALB :80 ── listener ── rule "/api/*"? no  ──▶ default: todo-tg-frontend ──▶ a healthy frontend task :80
```

Both parts of the app sit behind **one** address, so the browser sees one site. That is why the frontend never needs to know where the backend is, and why the security groups (chapter 19) never let the frontend talk to the backend.

## 22.2 The module

```powershell
New-Item -ItemType Directory ..\..\modules\loadbalancer -Force | Out-Null
```

**New file** `modules/loadbalancer/main.tf`:

```hcl
# Load balancer module: the single public entrance of the app.
#   browser --80--> ALB --/api/*--> target group "backend"  (port 8000)
#                       --the rest--> target group "frontend" (port 80)
# Floci 2.5.0: the ALB runs inside the Floci container. floci/compose.yaml publishes its port 80 as
# http://localhost:8080. Its security group is stored but not enforced.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "vpc_id" {
  description = "VPC of the target groups"
  type        = string
}

variable "subnet_ids" {
  description = "Public subnets for the ALB. AWS requires at least two Availability Zones."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "An Application Load Balancer needs subnets in at least two Availability Zones."
  }
}

variable "security_group_id" {
  description = "Security group of the ALB (sg-alb)"
  type        = string
}

variable "targets" {
  description = "Target groups to create: the port the tasks listen on and the page that proves they are alive"
  type = map(object({
    port        = number
    health_path = string
  }))
}

variable "default_target" {
  description = "Key in var.targets that receives every request no rule matches"
  type        = string
}

variable "path_rules" {
  description = "Path patterns per target, e.g. { backend = [\"/api/*\"] }"
  type        = map(list(string))
  default     = {}
}

# ---------------------------------------------------------------- the load balancer
resource "aws_lb" "this" {
  name               = "${var.name}-alb"
  load_balancer_type = "application" # works with HTTP, so it can route by path
  internal           = false         # reachable from the internet
  subnets            = var.subnet_ids
  security_groups    = [var.security_group_id]
  # Remove malformed HTTP headers instead of passing them to the app.
  drop_invalid_header_fields = true
  tags                       = { Name = "${var.name}-alb" }
}

# ---------------------------------------------------------------- target groups
# A target group is the list of tasks the ALB may send requests to. ECS adds and removes tasks.
resource "aws_lb_target_group" "this" {
  for_each = var.targets

  name     = "${var.name}-tg-${each.key}"
  vpc_id   = var.vpc_id
  port     = each.value.port
  protocol = "HTTP"
  # "ip": awsvpc tasks have their own IP address. ("instance" is for EC2 instances.)
  target_type = "ip"
  # When a task is removed, give its running requests 10 s to finish (default 300 s: slow in class).
  deregistration_delay = 10

  # The ALB calls this page on every task. Only healthy tasks get traffic.
  health_check {
    path                = each.value.health_path
    matcher             = "200"
    interval            = 10 # seconds between checks
    timeout             = 5  # seconds to wait for an answer
    healthy_threshold   = 2  # good answers in a row before "healthy"
    unhealthy_threshold = 3  # bad answers in a row before "unhealthy"
  }

  tags = { Name = "${var.name}-tg-${each.key}" }
}

# ---------------------------------------------------------------- listener and rules
# The listener accepts connections on port 80. (A real site adds HTTPS on 443 with an ACM certificate.)
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this[var.default_target].arn
  }

  tags = { Name = "${var.name}-http" }
}

# Rules are checked before the default action.
resource "aws_lb_listener_rule" "path" {
  for_each = var.path_rules

  listener_arn = aws_lb_listener.http.arn

  condition {
    path_pattern {
      values = each.value
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this[each.key].arn
  }

  tags = { Name = "${var.name}-rule-${each.key}" }
}

# ---------------------------------------------------------------- outputs
output "dns_name" {
  description = "DNS name of the ALB"
  value       = aws_lb.this.dns_name
}

output "target_group_arns" {
  description = "Target group ARN by name. ECS services register their tasks here."
  value       = { for key, group in aws_lb_target_group.this : key => group.arn }
  # An ECS service can only use a target group that is attached to a listener.
  depends_on = [aws_lb_listener.http, aws_lb_listener_rule.path]
}
```

- The module is **generic**: it knows nothing about "frontend" or "backend". You describe the targets and rules as **data** (maps) in the call below, and `for_each` builds them. The same module could serve an app with three parts.
- **`depends_on` on an output:** ECS refuses a target group that isn't attached to a listener yet. Anything that uses `target_group_arns` now waits for the listener and rules too.

**Add to** `envs/local/main.tf`:

```hcl
# Chapter 22: the Application Load Balancer. /api/* goes to the backend, everything else to the frontend.
module "loadbalancer" {
  source = "../../modules/loadbalancer"

  name              = var.name
  vpc_id            = module.network.vpc_id
  subnet_ids        = [for k, id in module.network.subnet_ids : id if startswith(k, "public-")]
  security_group_id = module.security.security_group_ids["alb"]
  targets = {
    frontend = { port = 80, health_path = "/healthz" }
    backend  = { port = 8000, health_path = "/api/health" }
  }
  default_target = "frontend"
  path_rules     = { backend = ["/api/*"] }
}
```

**Add to** `envs/local/outputs.tf`:

```hcl
output "alb_dns_name" {
  description = "DNS name of the load balancer"
  value       = module.loadbalancer.dns_name
}

output "app_url" {
  description = "Open this in the browser (floci/compose.yaml publishes the ALB's port 80 as 8080)"
  value       = "http://localhost:8080"
}
```

## 22.3 Run it

```powershell
terraform init
terraform apply
```

```
  # module.loadbalancer.aws_lb.this will be created
  # module.loadbalancer.aws_lb_listener.http will be created
  # module.loadbalancer.aws_lb_listener_rule.path["backend"] will be created
  # module.loadbalancer.aws_lb_target_group.this["backend"] will be created
  # module.loadbalancer.aws_lb_target_group.this["frontend"] will be created

Plan: 5 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 5 added, 0 changed, 0 destroyed.

Outputs:

alb_dns_name = "todo-alb-c5ad5751de364d63.elb.floci"
app_url = "http://localhost:8080"
...
```

**UI:** **ELB**: `todo-alb`, **active**, internet-facing.

## 22.4 Look at it

The rules, in the order the ALB checks them:

```powershell
$lb = aws elbv2 describe-load-balancers --names todo-alb --query "LoadBalancers[0].LoadBalancerArn" --output text
$listener = aws elbv2 describe-listeners --load-balancer-arn $lb --query "Listeners[0].ListenerArn" --output text
aws elbv2 describe-rules --listener-arn $listener --query "Rules[].[Priority,Conditions[0].PathPatternConfig.Values[0],Actions[0].TargetGroupArn]" --output table
```

```
-----------------------------------------------------------------------------------------------------------------------
|                                                    DescribeRules                                                    |
+---------+---------+-------------------------------------------------------------------------------------------------+
|  1      |  /api/* |  arn:aws:elasticloadbalancing:us-east-1:000000000000:targetgroup/todo-tg-backend/1cbc9bb4391f40b6  |
|  default|  None   |  arn:aws:elasticloadbalancing:us-east-1:000000000000:targetgroup/todo-tg-frontend/c15920b133a7483f |
+---------+---------+-------------------------------------------------------------------------------------------------+
```

Priority `1` is the `/api/*` rule; `default` (no condition) catches everything else.

The ALB already answers on http://localhost:8080. Ask it for a page:

```powershell
curl.exe -s -o NUL -w "HTTP %{http_code}`n" http://localhost:8080/
```

```
HTTP 503
```

**503 Service Unavailable**: the listener works, but the target groups are empty, so there's nobody to send the request to. Chapter 23 fills them.

**Floci notes:**

- On AWS you'd open `http://todo-alb-<id>.us-east-1.elb.amazonaws.com`. Floci's DNS name (`...elb.floci`) doesn't resolve on your laptop. Instead, `floci/compose.yaml` publishes the ALB's port 80 as **http://localhost:8080**.
- Floci runs the ALB inside its own container, which is why chapter 19 needed the FLOCI ONLY rules.

## 22.5 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `An Application Load Balancer needs subnets in at least two Availability Zones` | The subnet list has one subnet | Pass both public subnets |
| `curl: (7) Failed to connect to localhost port 8080` | Floci was started without the `8080:80` port, or Floci isn't running | Use the course's `floci/compose.yaml`; `docker ps` |
| `TargetGroupNotFound` or `target group ... does not have an associated load balancer` in chapter 23 | A service used the target group before the listener existed | Keep the `depends_on` on the output |

Next: [Chapter 23: The app goes live](23-services.md).
