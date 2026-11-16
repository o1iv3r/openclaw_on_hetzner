variable "ssh_public_key_path" {
  description = "Public half of the operator's SSH key, relative to this directory or absolute."
  type        = string
  default     = "../secrets/id_ed25519.pub"
}

variable "ssh_source_ips" {
  description = "Addresses allowed to reach SSH, in CIDR form. Default: everyone. Narrow it to your own (e.g. [\"198.51.100.7/32\"]) in a terraform.tfvars, which git ignores; the Hetzner web console still gets you in if your address changes."
  type        = list(string)
  default     = ["0.0.0.0/0", "::/0"]

  validation {
    condition     = length(var.ssh_source_ips) > 0 && alltrue([for c in var.ssh_source_ips : can(cidrhost(c, 0))])
    error_message = "ssh_source_ips must list at least one address in CIDR form."
  }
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
