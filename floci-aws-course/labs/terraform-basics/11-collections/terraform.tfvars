subnets = {
  "public-a" = { cidr = "10.11.1.0/24", az = "us-east-1a", tier = "public" }
  "app-a"    = { cidr = "10.11.11.0/24", az = "us-east-1a", tier = "app" }
  "app-b"    = { cidr = "10.11.12.0/24", az = "us-east-1b", tier = "app" }
  "db-a"     = { cidr = "10.11.21.0/24", az = "us-east-1a", tier = "db" }
}

ingress_rules = [
  { port = 80, description = "HTTP" },
  { port = 443, description = "HTTPS" },
]

report_buckets = ["tf-lab11-reports", "tf-lab11-exports"]
