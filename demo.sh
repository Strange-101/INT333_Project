#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$ROOT_DIR/terraform"
ANSIBLE_DIR="$ROOT_DIR/ansible"
TFVARS_FILE="$TF_DIR/terraform.tfvars"

tf_out() {
  terraform -chdir="$TF_DIR" output -raw "$1"
}

get_aws_region() {
  if [[ -f "$TFVARS_FILE" ]]; then
    local region
    region="$(grep -E '^[[:space:]]*aws_region[[:space:]]*=' "$TFVARS_FILE" | sed -E 's/.*=[[:space:]]*"([^"]+)".*/\1/' | head -n1 || true)"
    if [[ -n "$region" ]]; then
      echo "$region"
      return
    fi
  fi
  echo "ap-south-1"
}

get_ssh_key() {
  local inv_line key
  inv_line="$(tf_out ansible_inventory_line)"
  key="$(echo "$inv_line" | sed -E 's/.*ansible_ssh_private_key_file=([^ ]+).*/\1/')"
  echo "${key/#\~/$HOME}"
}

sync_inventory() {
  printf "[webservers]\n%s\n" "$(tf_out ansible_inventory_line)" > "$ANSIBLE_DIR/hosts.ini"
  echo "Updated $ANSIBLE_DIR/hosts.ini with IP $(tf_out public_ip)"
}

print_urls() {
  echo "Portfolio URL : $(tf_out portfolio_url)"
  echo "Nagios URL    : $(tf_out nagios_url)"
  echo "SSH Command   : $(tf_out ssh_command)"
}

run_ssh() {
  local ip key
  ip="$(tf_out public_ip)"
  key="$(get_ssh_key)"
  ssh -o StrictHostKeyChecking=accept-new -i "$key" "ubuntu@$ip" "$@"
}

usage() {
  cat <<EOF
Usage: ./demo.sh <command>

AWS & Terraform Commands:
  start          Start EC2, wait until running, refresh Terraform IP & update Ansible inventory
  stop           Stop EC2 instance to pause AWS charges
  status         Show EC2 instance state and live URLs
  update-ip      Update my_ip_cidr in terraform.tfvars to current public IP and apply SG rule
  urls           Print Portfolio URL, Nagios URL, and SSH command

SSH & Live Demo Commands:
  ssh [cmd]      SSH into EC2 (or run a remote command, e.g. ./demo.sh ssh "sudo systemctl status nginx")
  outage         Stop Nginx on EC2 (triggers Nagios CRITICAL alerts)
  recover        Start Nginx on EC2 (recovers Nagios checks to OK)
  deploy [tag]   Run Ansible playbook (all tasks, or pass tag: common|nginx|portfolio|nagios)
EOF
}

cmd="${1:-}"
shift || true

case "$cmd" in
  start)
    region="$(get_aws_region)"
    instance_id="$(tf_out instance_id)"
    echo "Starting EC2 instance $instance_id in $region..."
    aws ec2 start-instances --region "$region" --instance-ids "$instance_id" >/dev/null
    echo "Waiting for instance to reach running state..."
    aws ec2 wait instance-running --region "$region" --instance-ids "$instance_id"
    terraform -chdir="$TF_DIR" refresh >/dev/null
    sync_inventory
    print_urls
    ;;
  stop)
    region="$(get_aws_region)"
    instance_id="$(tf_out instance_id)"
    echo "Stopping EC2 instance $instance_id in $region..."
    aws ec2 stop-instances --region "$region" --instance-ids "$instance_id" >/dev/null
    echo "Stop requested. Compute & public IPv4 charges pause once stopped."
    ;;
  status)
    region="$(get_aws_region)"
    instance_id="$(tf_out instance_id)"
    state="$(aws ec2 describe-instances --region "$region" --instance-ids "$instance_id" \
      --query 'Reservations[0].Instances[0].State.Name' --output text)"
    echo "EC2 Instance  : $instance_id ($state)"
    print_urls
    ;;
  update-ip)
    if [[ ! -f "$TFVARS_FILE" ]]; then
      echo "Error: $TFVARS_FILE not found." >&2
      exit 1
    fi
    new_ip="$(curl -fsS https://checkip.amazonaws.com)/32"
    echo "Updating my_ip_cidr to $new_ip..."
    sed -i -E "s|^([[:space:]]*my_ip_cidr[[:space:]]*=).*|\1 \"$new_ip\"|" "$TFVARS_FILE"
    terraform -chdir="$TF_DIR" apply -auto-approve
    ;;
  urls)
    print_urls
    ;;
  ssh)
    run_ssh "$@"
    ;;
  outage)
    echo "Stopping Nginx on EC2 (simulating outage)..."
    run_ssh "sudo systemctl stop nginx && sudo systemctl is-active nginx || true"
    echo "Nginx stopped. Check Nagios at $(tf_out nagios_url)"
    ;;
  recover)
    echo "Starting Nginx on EC2 (recovering service)..."
    run_ssh "sudo systemctl start nginx && sudo systemctl is-active nginx"
    echo "Nginx started. Verify recovery at $(tf_out portfolio_url) and $(tf_out nagios_url)"
    ;;
  deploy)
    tag="${1:-}"
    if [[ -n "$tag" ]]; then
      (cd "$ANSIBLE_DIR" && ansible-playbook site.yml --tags "$tag")
    else
      (cd "$ANSIBLE_DIR" && ansible-playbook site.yml)
    fi
    ;;
  ""|-h|--help|help)
    usage
    ;;
  *)
    echo "Unknown command: $cmd" >&2
    usage
    exit 1
    ;;
esac
