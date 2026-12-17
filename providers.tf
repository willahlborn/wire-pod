provider "proxmox" {
  endpoint  = var.pm_endpoint
  api_token = var.pm_api_token # export TF_VAR_pm_api_token='user@realm!tokenid=uuid'
  insecure  = var.pm_insecure
}
