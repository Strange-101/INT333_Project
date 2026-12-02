# Project Guide: Files Explained, Live Demo & Viva Reference

---

## Part 1: Project Files Explained

Think of the project like opening a shop:
1. **Terraform (`terraform/`)** rents the server, sets up the firewall, and prints the IP address.
2. **Ansible (`ansible/`)** configures Ubuntu, installs **Nginx**, builds your React site locally (**Vite**), syncs it to EC2, and sets up **Nagios**.
3. **Nagios** checks every minute that Nginx is running, port 80 responds, and your actual portfolio page is served.

### Terraform (`terraform/`)
| File | What it does |
| :--- | :--- |
| `terraform/main.tf` | Single consolidated Infrastructure-as-Code file containing:<br>• **Providers:** `hashicorp/aws` (`~> 5.0`) with default project tags.<br>• **Variables:** AWS region (`ap-south-1`), `t3.micro`, `my_ip_cidr` (blocks `0.0.0.0/0`), SSH key path, Nagios port `8080`, `16 GB` disk.<br>• **Resources:** Default VPC + latest Ubuntu 24.04 LTS AMI lookups, SSH Key Pair, Security Group (`22` & `8080` restricted to `my_ip_cidr`, `80` public), and `t3.micro` EC2 instance with IMDSv2 enforced.<br>• **Outputs:** Prints `instance_id`, `public_ip`, `portfolio_url`, `nagios_url`, `ssh_command`, and `ansible_inventory_line`. |
| `terraform/terraform.tfvars.example` | Sample variables file showing what to copy into `terraform.tfvars` (gitignored). |

### Ansible (`ansible/`)
| File | What it does |
| :--- | :--- |
| `ansible/ansible.cfg` | Sets `inventory = hosts.ini`, disables `.retry` files, and enables SSH pipelining. |
| `ansible/hosts.ini.example` | Sample inventory file (copy to gitignored `hosts.ini` with EC2 IP). |
| `ansible/vars.yml.example` | Sample Nagios credential file (copy to gitignored `vars.yml` with `nagios_admin_password`). |
| `ansible/site.yml` | Single unified playbook organized into 4 tagged sections:<br>• **`common`:** Installs `curl`, `ca-certificates`, `rsync`, `unzip`.<br>• **`nginx`:** Installs Nginx, removes default site, deploys inline virtual host config, validates with `nginx -t`.<br>• **`portfolio`:** Runs `npm ci` + `VITE_BASE_PATH=/ npm run build` locally and syncs `portfolio/dist/` to `/var/www/portfolio/`.<br>• **`nagios`:** Configures Apache on port `8080`, installs Nagios 4 + plugins, sets bcrypt `htpasswd` auth, deploys checks, and validates configs. |
| `ansible/nagios/nagios4-vhost.conf.j2` | Apache port `8080` VirtualHost redirecting `/` to `/nagios4/`. |
| `ansible/nagios/nagios4-apache.conf.j2` | Apache CGI aliases + HTTP Basic Auth (`htpasswd.users`) for `/nagios4`. |
| `ansible/nagios/portfolio-monitoring.cfg.j2` | Nagios host (`portfolio-server`) and 3 service checks (`Portfolio HTTP Availability`, `Portfolio Content Check`, `Nginx Service`) running on 1-minute intervals. |

---

## Part 2: Helper Script (`./demo.sh`) — EC2, SSH & Demo Shortcuts

Use `./demo.sh` at the project root for all AWS, SSH, and demo commands:

| Command | What it does |
| :--- | :--- |
| `./demo.sh start` | Starts EC2, waits until running, refreshes Terraform IP, updates `ansible/hosts.ini`, and prints URLs |
| `./demo.sh stop` | Stops EC2 instance to pause compute & public IPv4 (`$0.005/hr`) charges |
| `./demo.sh status` | Shows EC2 state (`running`/`stopped`) and current URLs |
| `./demo.sh update-ip` | Updates `my_ip_cidr` in `terraform/terraform.tfvars` to your current public IP and runs `terraform apply` |
| `./demo.sh urls` | Prints Portfolio URL, Nagios URL, and SSH command |
| `./demo.sh ssh [cmd]` | Opens SSH to EC2 (or runs a remote command, e.g. `./demo.sh ssh "sudo systemctl status nginx"`) |
| `./demo.sh outage` | Stops Nginx on EC2 via SSH (triggers Nagios `CRITICAL` alerts) |
| `./demo.sh recover` | Starts Nginx on EC2 via SSH (recovers Nagios checks to `OK`) |
| `./demo.sh deploy [tag]` | Runs `ansible-playbook site.yml` (optionally pass `common`, `nginx`, `portfolio`, or `nagios`) |

### Recreating From Scratch (After `terraform destroy`)
```bash
cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
terraform apply
printf "[webservers]\n%s\n" "$(terraform output -raw ansible_inventory_line)" > ../ansible/hosts.ini
cd ../ansible
ansible webservers -m ping
ansible-playbook site.yml
```

---

## Part 3: Live Demo Script for Evaluators

1. **Terraform (`terraform/`):** Run `terraform output` and `terraform plan` (shows `No changes`).
2. **Ansible (`ansible/`):** Run `./demo.sh deploy` (or `ansible-playbook site.yml`, shows idempotency with `changed=0`).
3. **Live Portfolio:** Open `portfolio_url` (`http://<PUBLIC_IP>/`, printed by `./demo.sh urls`).
4. **Nagios Dashboard:** Open `nagios_url` (`http://<PUBLIC_IP>:8080/nagios4/`), log in as `nagiosadmin`, open **Services** and show all 3 checks **OK**.
5. **Live Outage & Recovery:**
   ```bash
   ./demo.sh outage   # Stops Nginx over SSH
   ```
   * Force Check twice (or wait 1–2 min) in Nagios → all 3 checks turn **CRITICAL**, while Nagios on `:8080` remains accessible.
   ```bash
   ./demo.sh recover  # Starts Nginx over SSH
   ```
   * Force Check (or wait ~1 min) → all 3 checks return to **OK**.

---

## Part 4: Quick Viva Q&A Reference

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

## Part 5: Final Cleanup

```bash
cd /home/kunal/Projects/WEB_PORTFOLIO-main/terraform
terraform destroy
```
Type `yes` when prompted to remove all AWS resources.
