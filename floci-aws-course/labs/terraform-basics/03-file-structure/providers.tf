# providers.tf: how to connect to each provider. Here: AWS, emulated by Floci.
provider "aws" {
  region                  = "us-east-1"
  profile                 = "floci"
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  s3_use_path_style       = true

  endpoints {
    logs      = "http://localhost:4566"
    s3        = "http://localhost:4566"
    s3control = "http://localhost.floci.io:4566"
    sts       = "http://localhost:4566"
  }

  default_tags {
    tags = {
      Course    = "terraform-basics"
      ManagedBy = "terraform"
    }
  }
}
