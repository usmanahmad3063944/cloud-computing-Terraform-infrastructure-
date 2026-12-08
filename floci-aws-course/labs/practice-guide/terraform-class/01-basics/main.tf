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

output "pet_path" {
  description = "Where the pet file was written"
  value       = local_file.pet.filename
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
 