module "files_dev" {
  source      = "./modules/files"
  prefix      = "dev"
  count_files = 3
}

output "dev_paths" {
  value = module.files_dev.paths
}