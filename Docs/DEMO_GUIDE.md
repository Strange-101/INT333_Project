# Live Demo & Viva Guide

Quick reference for stopping/starting the EC2 instance to save AWS costs, adjusting your IP on college/hotspot Wi-Fi, running the live evaluation demo, and answering common viva questions.

---

## 1. Pause AWS Costs Between Practice & Demo (Stop Instead of Destroy)

Stopping the EC2 instance pauses compute (`t3.micro`) and public IPv4 (`$0.005/hr`) charges while keeping Nginx, your deployed portfolio, and Nagios Core intact on the 16 GB EBS disk.

### Stop EC2
```bash
cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
aws ec2 stop-instances --instance-ids "$(terraform output -raw instance_id)"
```

### Start EC2 Before Your Demo
```bash
cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
aws ec2 start-instances --instance-ids "$(terraform output -raw instance_id)"
```

Wait ~20–30 seconds for Ubuntu to boot, then refresh Terraform state to get the **new** public IP:
```bash
terraform refresh
terraform output
```

Update Ansible's inventory file automatically (avoids trailing prompt symbols):
```bash
printf "[webservers]\n%s\n" "$(terraform output -raw ansible_inventory_line)" > ../ansible/inventory/hosts.ini
```

> Nginx, Apache2, and Nagios4 are enabled at boot, so everything starts automatically when EC2 boots.

---

## 2. Switching Networks (Home Wi-Fi → College Wi-Fi / Hotspot)

Your Security Group restricts **SSH (22)** and **Nagios (8080)** to `my_ip_cidr` in `terraform/terraform.tfvars`. If you switch networks on demo day, update the firewall rule in ~5 seconds:

1. Check your current public IP:
   ```bash
   curl -s https://checkip.amazonaws.com
   ```
2. Edit `terraform/terraform.tfvars` and set:
   ```hcl
   my_ip_cidr = "<YOUR_CURRENT_IP>/32"
   ```
3. Apply only the Security Group update:
   ```bash
   cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
   terraform apply
   ```

---

## 3. Recreating Everything From Scratch (After `terraform destroy`)

If you destroyed the infrastructure completely, rebuild the entire stack in ~3 minutes:

```bash
# 1. Update my_ip_cidr in terraform/terraform.tfvars if your IP changed
cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
terraform apply

# 2. Update Ansible inventory with the new EC2 IP
printf "[webservers]\n%s\n" "$(terraform output -raw ansible_inventory_line)" > ../ansible/inventory/hosts.ini

# 3. Wait ~25 seconds for SSH to come up, then verify and run site.yml
cd ../ansible
ansible webservers -m ping
ansible-playbook playbooks/site.yml
```

*(Your `ansible/group_vars/all.yml` password file stays saved locally.)*

---

## 4. Live Demo Script for Evaluators

Get your current URLs before starting:
```bash
cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
terraform output
```

### Step 1: Demonstrate Infrastructure as Code (Terraform)
```bash
terraform plan
```
* Shows `No changes. Your infrastructure matches the configuration.`
* Point out `terraform/main.tf` (dynamic Ubuntu AMI lookup, Security Group restricting 22 & 8080 to your IP, public port 80, IMDSv2).

### Step 2: Demonstrate Configuration Management & Idempotency (Ansible)
```bash
cd ../ansible
ansible-playbook playbooks/site.yml
```
* Shows all tasks succeeding with `changed=0` (idempotent).
* Point out that Vite builds `portfolio/client/dist/` **locally** (`VITE_BASE_PATH=/ npm run build`) and transfers static files via `rsync`—no Node.js needed on the EC2 server.

### Step 3: Show Live Portfolio Website
* Open `portfolio_url` (`http://<PUBLIC_IP>/`) in your browser.
* Show that the React app, images, and CV downloads work directly from root `/`.

### Step 4: Show Nagios Core Dashboard
* Open `nagios_url` (`http://<PUBLIC_IP>:8080/nagios4/`).
* Sign in with username `nagiosadmin` and your password from `ansible/group_vars/all.yml`.
* Click **Services** in the left sidebar and show `portfolio-server` checks all green (**OK**):
  * `Portfolio HTTP Availability`
  * `Portfolio Content Check`
  * `Nginx Service`

### Step 5: Live Failure & Recovery Demonstration
1. **Stop Nginx on EC2:**
   ```bash
   ssh -i ~/.ssh/id_ed25519 ubuntu@$(cd ../terraform && terraform output -raw public_ip) "sudo systemctl stop nginx"
   ```
2. **Trigger immediate checks in Nagios (no waiting 2 minutes):**
   * In Nagios **Services**, click `Portfolio HTTP Availability` → **Re-schedule the next check of this service** → check **Force Check** → **Commit** (do twice to move from `SOFT` to `HARD CRITICAL`).
   * Repeat for `Portfolio Content Check` and `Nginx Service` (or wait ~1–2 minutes for automatic polling).
   * Refresh **Services** → all three checks display red **CRITICAL**.
   * Refresh the portfolio browser tab (`http://<PUBLIC_IP>/`) → site is unreachable.
   * Point out that the Nagios dashboard stayed online because Nagios runs on Apache port `8080`, separate from Nginx port `80`.
3. **Restart Nginx on EC2:**
   ```bash
   ssh -i ~/.ssh/id_ed25519 ubuntu@$(cd ../terraform && terraform output -raw public_ip) "sudo systemctl start nginx"
   ```
4. **Verify recovery:**
   * Wait ~1 minute (or click **Force Check** once on each service) → all three checks return to green **OK**.
   * Refresh the portfolio browser tab → website loads normally again.

---

## 5. Quick Viva Q&A Reference

* **Why make Vite `base` configurable instead of hardcoding `/`?**
  So `VITE_BASE_PATH=/` builds for root hosting on EC2/Nginx while the default `/WEB_PORTFOLIO/` keeps `.github/workflows/deploy.yml` working for GitHub Pages.
* **Why build the React app locally in Ansible instead of on EC2?**
  Building locally keeps the production `t3.micro` server lean without installing Node.js/npm or `node_modules` on EC2.
* **Why put Nagios on port `8080` instead of behind Nginx on port `80`?**
  If Nginx served Nagios too, stopping Nginx during failure testing would lock us out of the Nagios dashboard. Isolating Apache on `8080` keeps monitoring reachable during web server outages.
* **Why check content (`-s "Kunal Mahore"`) in addition to HTTP availability?**
  Checking only port `80` or status `200` would pass even if Nginx served a blank page or wrong site. Content verification confirms the actual portfolio HTML is served.
* **What is the limitation of the Host Availability check here?**
  Nagios is installed on the same EC2 instance (`127.0.0.1`) it monitors. If the EC2 instance crashes or loses network connectivity, Nagios goes down with it; in production, Nagios runs on a separate monitoring server.

---

## 6. Final Cleanup (After College Evaluation)

Delete all AWS resources completely to ensure zero ongoing charges:
```bash
cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
terraform destroy
```
Type `yes` when prompted.
