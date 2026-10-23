output "ipv4_address" {
  value = hcloud_server.openclaw.ipv4_address
}

output "ipv6_address" {
  value = hcloud_server.openclaw.ipv6_address
}

output "admin_user" {
  value = var.admin_user
}

output "service_user" {
  value = var.service_user
}
