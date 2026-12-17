output "web_ui" {
  value = "http://${local.ip}:8080"
}

output "ssh" {
  value = "ssh root@${local.ip}"
}
