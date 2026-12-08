# Inputs of the local environment. Their values are in terraform.tfvars.
# Each chapter adds the variables it needs at the end of this file.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "vpc_cidr" {
  description = "IP range of the VPC"
  type        = string
}

variable "subnets" {
  description = "Subnets to create (see modules/network/variables.tf)"
  type = map(object({
    cidr = string
    az   = string
    tier = string
  }))
}

variable "nat_subnet" {
  description = "Public subnet that holds the NAT gateway"
  type        = string
}

variable "nacl_db_deny_test" {
  description = "Chapter 16 test: add a DENY for Postgres from the app subnets to the db NACL"
  type        = bool
  default     = false
}

variable "db_allow_backend" {
  description = "Chapter 23 test: false removes the backend -> database security group rule"
  type        = bool
  default     = true
}

variable "ecr_keep_images" {
  description = "How many newest images each ECR repository keeps"
  type        = number
  default     = 10
}

variable "db_password_version" {
  description = "Increase by 1 to store a new database password (only used by a new, empty database)"
  type        = number
  default     = 1
}

variable "app_version" {
  description = "Image tag of the backend and frontend in ECR (chapter 20)"
  type        = string
}

variable "backend_count" {
  description = "Number of backend tasks"
  type        = number
  default     = 1
}

variable "frontend_count" {
  description = "Number of frontend tasks"
  type        = number
  default     = 1
}

variable "ec2_lab_enabled" {
  description = "Chapter 24: create the EC2 lab instance"
  type        = bool
  default     = false
}

variable "ec2_lab_allow_http_out" {
  description = "Chapter 24 exercise 1: allow HTTP (80) out from the lab instance"
  type        = bool
  default     = false
}

variable "ec2_lab_allow_db_out" {
  description = "Chapter 24 exercise 2: allow Postgres (5432) out from the lab instance to sg-db"
  type        = bool
  default     = false
}

variable "ec2_lab_db_allows_lab" {
  description = "Chapter 24 exercise 2: let sg-db accept 5432 from the lab instance (works on AWS, not on Floci 2.5.0)"
  type        = bool
  default     = false
}
