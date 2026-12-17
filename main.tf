locals {
  ip = split("/", var.ipv4_cidr)[0]
}

resource "proxmox_virtual_environment_container" "wirepod" {
  node_name     = var.pm_node
  vm_id         = var.vm_id
  description   = "wire-pod voice server for Vector. Managed by Terraform (ahlborn/wire-pod)."
  tags          = ["terraform", "wire-pod"]
  unprivileged  = true
  start_on_boot = true
  started       = true

  features {
    nesting = true # systemd in Debian 12 CTs is happier with nesting
  }

  operating_system {
    template_file_id = var.template_file_id
    type             = "debian"
  }

  cpu {
    cores = var.cores
  }

  memory {
    dedicated = var.memory_mb
    swap      = 512
  }

  disk {
    datastore_id = var.rootfs_datastore
    size         = var.disk_gb
  }

  network_interface {
    name    = "eth0"
    bridge  = var.bridge
    vlan_id = var.vlan_id
  }

  initialization {
    hostname = var.hostname

    ip_config {
      ipv4 {
        address = var.ipv4_cidr
        gateway = var.ipv4_gateway
      }
    }

    dynamic "dns" {
      for_each = length(var.dns_servers) > 0 ? [1] : []
      content {
        servers = var.dns_servers
      }
    }

    user_account {
      keys = [trimspace(file(pathexpand(var.ssh_public_key_path)))]
    }
  }
}

# Install / converge wire-pod. Re-runs when the CT is replaced, the script changes, or the ref changes.
resource "terraform_data" "install" {
  triggers_replace = [
    proxmox_virtual_environment_container.wirepod.id,
    filesha256("${path.module}/scripts/install-wirepod.sh"),
    sha256(join("", [for f in sort(fileset("${path.module}/patches", "*.patch")) : filesha256("${path.module}/patches/${f}")])),
    var.wirepod_ref,
  ]

  connection {
    type  = "ssh"
    host  = local.ip
    user  = "root"
    agent = true
  }

  provisioner "remote-exec" {
    inline = ["rm -rf /root/wirepod-patches && mkdir -p /root/wirepod-patches"]
  }

  provisioner "file" {
    source      = "${path.module}/patches/"
    destination = "/root/wirepod-patches"
  }

  provisioner "file" {
    source      = "${path.module}/scripts/install-wirepod.sh"
    destination = "/root/install-wirepod.sh"
  }

  provisioner "remote-exec" {
    inline = [
      "chmod 0755 /root/install-wirepod.sh",
      "WIREPOD_REF='${var.wirepod_ref}' /root/install-wirepod.sh",
    ]
  }
}

# Install / converge vector-search-proxy (wire-pod -> Claude with kid-safe web search).
# Re-runs when the CT is replaced or any file in proxy/ changes. The installer is idempotent.
resource "terraform_data" "vector_proxy" {
  triggers_replace = [
    proxmox_virtual_environment_container.wirepod.id,
    sha256(join("", [for f in sort(fileset("${path.module}/proxy", "*")) : filesha256("${path.module}/proxy/${f}")])),
  ]

  depends_on = [terraform_data.install]

  connection {
    type  = "ssh"
    host  = local.ip
    user  = "root"
    agent = true
  }

  provisioner "remote-exec" {
    inline = ["rm -rf /tmp/vector-proxy && mkdir -p /tmp/vector-proxy"]
  }

  provisioner "file" {
    source      = "${path.module}/proxy/"
    destination = "/tmp/vector-proxy"
  }

  provisioner "remote-exec" {
    inline = [
      "chmod 0755 /tmp/vector-proxy/install-proxy.sh",
      "cd /tmp/vector-proxy && ./install-proxy.sh",
    ]
  }
}
