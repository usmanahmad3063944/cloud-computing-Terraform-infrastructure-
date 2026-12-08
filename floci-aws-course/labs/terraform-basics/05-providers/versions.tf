# versions.tf: WHICH Terraform and WHICH providers this project needs.
terraform {
  # "~> 1.17.0" means: 1.17.x only (1.17.0, 1.17.1, 1.17.2 ...), never 1.18.
  required_version = "~> 1.17.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws" # registry.terraform.io/hashicorp/aws
      version = "6.74.0"        # exact pin: everyone in the class gets the same provider
      # Other forms you will see:
      #   ">= 6.0"          any version 6.0 or newer
      #   "~> 6.74"         6.74 or newer, but below 7.0
      #   ">= 6.70, < 6.80" a range
    }
  }
}
