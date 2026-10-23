variable "ssh_public_key_path" {
  description = "Public half of the operator's SSH key, relative to this directory or absolute."
  type        = string
  default     = "../secrets/id_ed25519.pub"
}

variable "admin_user" {
  description = "Name of the sudo user cloud-init creates for the operator."
  type        = string
  default     = "admin"
}

variable "service_user" {
  description = "Name of the unprivileged user that runs OpenClaw under rootless Podman."
  type        = string
  default     = "openclaw"
}
