# wire-pod

Self-hosted [wire-pod](https://github.com/kercre123/wire-pod) for Vector (OSKR), deployed as an unprivileged Debian 12 LXC on Proxmox.

## Deploy

```sh
cp terraform.tfvars.example terraform.tfvars   # fill in
export TF_VAR_pm_api_token='terraform@pve!wirepod=<secret>'
ssh-add ~/.ssh/id_ed25519                       # provisioner uses the agent
terraform init
terraform plan -out tfplan && terraform apply tfplan
```

State: `s3://ahlborn-terraform-state/wire-pod/terraform.tfstate` (native S3 locking).

## After apply (one-time, manual)

1. Open the `web_ui` output and finish wire-pod setup. Knowledge graph: Custom/OpenAI-compatible,
   endpoint `https://api.anthropic.com/v1/`, Haiku model, key from the Max-linked API org.
2. Point Vector at wire-pod (OSKR: over SSH, after backing up `server_config.json`).
3. Test: "Hey Vector, what's the weather?" / "I have a question…"

## Notes
- wire-pod must share an L2 segment with Vector (`escapepod.local` via mDNS).
- Re-running `apply` only reinstalls if the CT, `scripts/install-wirepod.sh`, or `wirepod_ref` changes.
- Pin `wirepod_ref` to a SHA once it works.
