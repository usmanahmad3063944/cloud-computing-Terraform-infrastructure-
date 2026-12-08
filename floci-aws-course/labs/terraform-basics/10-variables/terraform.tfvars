# Values for this lab's variables. Terraform loads terraform.tfvars automatically.
# Never put secrets here: this file is usually committed. api_key comes from TF_VAR_api_key instead.
environment    = "dev"
retention_days = 7
allowed_cidrs  = ["10.0.0.0/16", "192.168.1.0/24"]

tags = {
  Team       = "platform"
  CostCenter = "1234"
}

alerts = {
  email     = "ops@example.com"
  threshold = 100
}
