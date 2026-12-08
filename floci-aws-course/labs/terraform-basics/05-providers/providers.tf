# providers.tf: HOW to talk to AWS. Here: two configurations of the SAME provider.

# 1) The default provider: us-east-1. Resources without a "provider =" line use this one.
provider "aws" {
  region                  = "us-east-1"
  profile                 = "floci"
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true

  # endpoints: send each service's API calls to Floci instead of real AWS.
  # A service NOT listed here would go to real AWS (and fail, because the keys are fake).
  endpoints {
    sqs = "http://localhost:4566"
    ssm = "http://localhost:4566"
    sts = "http://localhost:4566"
  }

  default_tags {
    tags = {
      Course    = "terraform-basics"
      ManagedBy = "terraform"
    }
  }
}

# 2) A second configuration with an ALIAS: us-west-2.
provider "aws" {
  alias                   = "west"
  region                  = "us-west-2"
  profile                 = "floci"
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true

  endpoints {
    sqs = "http://localhost:4566"
    ssm = "http://localhost:4566"
    sts = "http://localhost:4566"
  }

  default_tags {
    tags = {
      Course    = "terraform-basics"
      ManagedBy = "terraform"
      Copy      = "disaster-recovery"
    }
  }
}
