# The local (Floci) environment. Each chapter adds one module block below.

# Chapter 15: VPC, subnets, internet gateway, NAT gateway, route tables.
module "network" {
  # Path to the module folder, relative to this file.
  source = "../../modules/network"

  name       = var.name
  vpc_cidr   = var.vpc_cidr
  subnets    = var.subnets
  nat_subnet = var.nat_subnet

  # Chapter 16 test switch, normally false. Run with "-var=nacl_db_deny_test=true" to add the DENY rules.
  nacl_db_deny_test = var.nacl_db_deny_test
}

# Chapter 17: S3 bucket for todo attachments. (The Terraform state bucket lives in bootstrap/.)
module "storage" {
  source = "../../modules/storage"

  bucket_name = "${var.name}-attachments"
  # Classroom setting: let `terraform destroy` remove the bucket with its files (chapter 25).
  force_destroy = true
}

# Chapter 18: IAM roles for the ECS tasks. (Chapter 19 adds the security groups to this module.)
module "security" {
  source = "../../modules/security"

  name   = var.name
  vpc_id = module.network.vpc_id
  # Test switch, normally true. "-var=db_allow_backend=false" removes backend -> db (chapter 23).
  db_allow_backend       = var.db_allow_backend
  attachments_bucket_arn = module.storage.bucket_arn
  # Classroom: allow `aws sts assume-role` on the task roles so you can test them (chapter 18).
  allow_role_testing = true
  # FLOCI ONLY: Floci's load balancer sends from the Floci container, which has this fixed address
  # (floci/compose.yaml, ipv4_address). Delete this line on real AWS.
  floci_alb_source_cidr = "172.30.0.10/32"
}

# Chapter 20: private ECR repositories for the app images.
module "registry" {
  source = "../../modules/registry"

  repositories = ["${var.name}-frontend", "${var.name}-backend"]
  keep_images  = var.ecr_keep_images
  # Classroom setting: let `terraform destroy` remove repositories that still hold images (chapter 25).
  force_delete = true
}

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

# Chapter 23: the FastAPI backend as an ECS service.
module "backend" {
  source = "../../modules/backend"

  name                      = var.name
  cluster_arn               = module.cluster.cluster_arn
  image                     = "${module.registry.repository_urls["${var.name}-backend"]}:${var.app_version}"
  subnet_ids                = [for k, id in module.network.subnet_ids : id if startswith(k, "app-")]
  security_group_id         = module.security.security_group_ids["backend"]
  execution_role_arn        = module.security.task_execution_role_arn
  task_role_arn             = module.security.backend_task_role_arn
  target_group_arn          = module.loadbalancer.target_group_arns["backend"]
  db_host                   = module.database.db_host
  db_name                   = module.database.db_name
  db_password_parameter_arn = module.database.db_password_parameter_arn
  attachments_bucket        = module.storage.bucket_name
  desired_count             = var.backend_count
  # http://localhost:8080 is plain HTTP, so cookies cannot require HTTPS. Keep the default (true) on AWS.
  cookie_secure = false
  # Floci only: S3 is at http://floci:4566/<bucket>. Leave this map out on real AWS.
  extra_environment = {
    AWS_ENDPOINT_URL    = "http://floci:4566"
    S3_FORCE_PATH_STYLE = "true"
  }
}

# Chapter 23: the React frontend (nginx) as an ECS service.
module "frontend" {
  source = "../../modules/frontend"

  name               = var.name
  cluster_arn        = module.cluster.cluster_arn
  image              = "${module.registry.repository_urls["${var.name}-frontend"]}:${var.app_version}"
  subnet_ids         = [for k, id in module.network.subnet_ids : id if startswith(k, "app-")]
  security_group_id  = module.security.security_group_ids["frontend"]
  execution_role_arn = module.security.task_execution_role_arn
  target_group_arn   = module.loadbalancer.target_group_arns["frontend"]
  desired_count      = var.frontend_count
}

# Chapter 24: EC2 side lab (one instance, user data, SSM Run Command, egress rules).
# Off by default. Turn it on in terraform.tfvars with ec2_lab_enabled = true, and off again after.
module "ec2_lab" {
  source = "../../modules/ec2-lab"
  count  = var.ec2_lab_enabled ? 1 : 0

  name                 = var.name
  vpc_id               = module.network.vpc_id
  subnet_id            = module.network.subnet_ids["app-a"]
  db_security_group_id = module.security.security_group_ids["db"]
  allow_http_out       = var.ec2_lab_allow_http_out
  allow_db_out         = var.ec2_lab_allow_db_out
  db_allows_lab        = var.ec2_lab_db_allows_lab
}
