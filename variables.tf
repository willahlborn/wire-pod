# --- Proxmox ---
variable "pm_endpoint" {
  description = "Proxmox API URL, e.g. https://pve1.lan:8006/"
  type        = string
}

variable "pm_api_token" {
  description = "Proxmox API token: user@realm!tokenid=secret"
  type        = string
  sensitive   = true
}

variable "pm_insecure" {
  description = "Skip TLS verification (self-signed PVE cert)"
  type        = bool
  default     = true
}

variable "pm_node" {
  description = "Proxmox node to place the container on"
  type        = string
}

# --- Container ---
variable "vm_id" {
  description = "CT ID"
  type        = number
}

variable "hostname" {
  type    = string
  default = "wire-pod"
}

variable "template_file_id" {
  description = "Debian 12 LXC template volume, e.g. local:vztmpl/debian-12-standard_12.7-1_amd64.tar.zst (check: pveam list local)"
  type        = string
}

variable "rootfs_datastore" {
  type = string
}

variable "disk_gb" {
  type    = number
  default = 16 # Go toolchain + VOSK models
}

variable "cores" {
  type    = number
  default = 2
}

variable "memory_mb" {
  type    = number
  default = 2048
}

# --- Network ---
variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_id" {
  description = "VLAN tag; must be the same L2 segment as Vector for mDNS. null = untagged."
  type        = number
  default     = null
}

variable "ipv4_cidr" {
  description = "Static address, e.g. 192.168.20.50/24"
  type        = string
}

variable "ipv4_gateway" {
  type = string
}

variable "dns_servers" {
  type    = list(string)
  default = []
}

# --- Access / app ---
variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "wirepod_ref" {
  description = "Git ref of kercre123/wire-pod to deploy. Pin a commit SHA for reproducibility."
  type        = string
  default     = "main"
}
