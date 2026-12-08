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