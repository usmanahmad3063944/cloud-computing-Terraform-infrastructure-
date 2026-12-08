output "paths" {
  value = local_file.f[*].filename
}