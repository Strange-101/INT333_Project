# Automated Website Deployment and Monitoring Using Terraform, Ansible, and Nagios Core

A working DevOps project demonstrating **Infrastructure as Code (Terraform)**, **Configuration Management & Automated Deployment (Ansible)**, and **Continuous Monitoring (Nagios Core)** for a React 19 + Vite 8 personal portfolio website hosted on AWS EC2 (Ubuntu 24.04 LTS) with Nginx.

---

## Architecture Overview

```text
Local Portfolio Source (portfolio/)
        │
        ▼  [Ansible local build: npm ci && VITE_BASE_PATH=/ npm run build]
Production dist/ Bundle
        │
        ▼  [Ansible synchronize over SSH -> /var/www/portfolio/]
AWS EC2 Ubuntu 24.04 LTS (provisioned by Terraform)
   ├── Nginx (Port 80, Public 0.0.0.0/0) ──▶ Serves React Portfolio at /
   └── Nagios Core 4 + Apache2 (Port 8080, Restricted to Admin IP + Basic Auth)
          ├── Host Check: portfolio-server (check_ping)
          ├── Check 1: Portfolio HTTP Availability (check_http on port 80)
          ├── Check 2: Portfolio Content Check (check_http verifying "Kunal Mahore")
          └── Check 3: Nginx Service (check_procs verifying nginx processes >= 1)
```

### Key Architectural Decisions
* **Local Vite build (`delegate_to: localhost`):** Ansible builds `portfolio/dist/` locally and transfers only static production assets via `rsync`, avoiding installing Node.js on the production EC2 server.
* **Configurable Vite `base` path:** [portfolio/vite.config.js](portfolio/vite.config.js) uses `process.env.VITE_BASE_PATH || '/WEB_PORTFOLIO/'`, keeping GitHub Pages compatibility while allowing EC2 root deployment (`VITE_BASE_PATH=/`).
* **Nagios isolated on Apache port `8080`:** Nginx serves the portfolio on port `80`, while Nagios runs on Apache2 port `8080`. Stopping `nginx` during failure testing does **not** take down the Nagios dashboard.

---

## Repository Structure

```text
WEB_PORTFOLIO-main/
├── .github/workflows/deploy.yml          # GitHub Pages CI/CD workflow
├── terraform/                            # AWS Infrastructure as Code
│   ├── main.tf                           # Providers, variables, EC2/SG/KeyPair, outputs
│   └── terraform.tfvars.example
├── ansible/                              # Configuration management & deployment
│   ├── ansible.cfg
│   ├── hosts.ini.example
│   ├── vars.yml.example
│   ├── site.yml                          # Unified playbook (tags: common, nginx, portfolio, nagios)
│   └── nagios/
│       ├── nagios4-vhost.conf.j2
│       ├── nagios4-apache.conf.j2
│       └── portfolio-monitoring.cfg.j2
├── portfolio/                            # React 19 + Vite 8 portfolio application
│   ├── index.html
│   ├── package.json
│   ├── vite.config.js
│   ├── public/
│   └── src/
├── Docs/                                 # Demo/file guide & presentation deck
│   ├── GUIDE.md
│   ├── PRESENTATION.md
│   └── DevOps_Project_Presentation.pptx
├── .gitignore                            # Excludes tfstate, tfvars, SSH keys, hosts.ini, vars.yml
├── demo.sh                               # Helper script for AWS EC2, SSH, deploy & demo commands
└── README.md
```

---

## Prerequisites (Local Control Machine)

* **Terraform** (`>= 1.5.0`)
* **Ansible** (`ansible-playbook`)
* **AWS CLI** (`aws configure` or `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` env vars)
* **Node.js & npm** (for building the React + Vite frontend locally)
* **SSH key pair** (e.g., `~/.ssh/id_ed25519` and `~/.ssh/id_ed25519.pub`)

---

## Step-by-Step Setup & Execution

### 1. Provision AWS Infrastructure with Terraform

Configure AWS credentials (never store keys in project files):
```bash
aws configure
aws sts get-caller-identity
```

Create your local variables file and add your public IPv4 CIDR (`curl -s https://checkip.amazonaws.com`):
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars and set my_ip_cidr = "YOUR_PUBLIC_IP/32"
```

Run Terraform:
```bash
terraform init       # Download AWS provider plugin
terraform validate   # Verify syntax and configuration validity
terraform plan       # Preview resources to be created
terraform apply      # Provision Key Pair, Security Group, and Ubuntu EC2 instance
```

Save the Terraform outputs (`public_ip`, `portfolio_url`, `nagios_url`, `ansible_inventory_line`).

---

### 2. Configure Ansible Inventory & Nagios Credentials

Create your local inventory and variables files (both ignored by Git):
```bash
cd ../ansible
cp hosts.ini.example hosts.ini
# Paste the ansible_inventory_line from `terraform output` into hosts.ini

cp vars.yml.example vars.yml
# Set a strong nagios_admin_password (>= 10 characters) in vars.yml
```

Verify SSH + Ansible connectivity:
```bash
ansible webservers -m ping
```

---

### 3. Configure Server, Deploy Portfolio & Enable Nagios

Run the complete end-to-end playbook:
```bash
ansible-playbook site.yml
```

You can also run individual stages using Ansible tags:
* **Redeploy portfolio after frontend edits:**
  ```bash
  ansible-playbook site.yml --tags portfolio
  ```
* **Reapply Nagios configuration changes:**
  ```bash
  ansible-playbook site.yml --tags nagios
  ```

Running `site.yml` repeatedly is idempotent—it reports `changed=0` when no source or config changes exist.

---

## Monitoring Checks Configured in Nagios

Nagios configuration is defined in [ansible/nagios/portfolio-monitoring.cfg.j2](ansible/nagios/portfolio-monitoring.cfg.j2) and validated with `nagios4 -v /etc/nagios4/nagios.cfg` before reloading:

1. **Portfolio HTTP Availability (`check_portfolio_http`):** Uses `check_http` against port `80` (`/`) to verify HTTP `200 OK` and detect socket/connection errors or HTTP failures.
2. **Portfolio Content Check (`check_portfolio_content`):** Uses `check_http -s "Kunal Mahore"` to verify the served HTML actually contains the portfolio title/author string rather than a blank or wrong page.
3. **Nginx Service (`check_nginx_procs`):** Uses `check_procs -c 1: -C nginx` to verify active `nginx` processes are running.
4. **Host Availability (`portfolio-server`):** Uses `check-host-alive` (`check_ping` on `127.0.0.1`).
   * *Architectural limitation:* Running Nagios on the same EC2 instance it monitors means a host ping only verifies local responsiveness; if the EC2 instance itself stops or crashes, Nagios goes down with it. In production, Nagios runs on an external monitoring server.

*Check timing:* `check_interval = 1`, `retry_interval = 1`, `max_check_attempts = 2` (1-minute units).

---

## Failure & Recovery Demonstration

You can run the demo commands directly with `./demo.sh`:
```bash
./demo.sh urls       # Show Portfolio URL, Nagios URL, and SSH command
./demo.sh outage     # Stop Nginx on EC2 via SSH (triggers CRITICAL alerts)
./demo.sh recover    # Start Nginx on EC2 via SSH (recovers to OK)
```

Manual steps:
1. Open the live portfolio at `http://<EC2_PUBLIC_IP>/` and Nagios dashboard at `http://<EC2_PUBLIC_IP>:8080/nagios4/` (log in as `nagiosadmin`).
2. Confirm `Portfolio HTTP Availability`, `Portfolio Content Check`, and `Nginx Service` show **OK** (green).
3. Stop Nginx on EC2: `./demo.sh outage` (or `ssh -i ~/.ssh/id_ed25519 ubuntu@<EC2_PUBLIC_IP> "sudo systemctl stop nginx"`).
4. Wait 1–2 minutes and refresh Nagios **Services** → all three checks transition to **CRITICAL** (red).
5. Restart Nginx on EC2: `./demo.sh recover` (or `ssh -i ~/.ssh/id_ed25519 ubuntu@<EC2_PUBLIC_IP> "sudo systemctl start nginx"`).
6. Wait 1–2 minutes and refresh Nagios **Services** → all three checks recover to **OK** (green).

---

## Security Practices Implemented

* **Restricted Firewall Rules:** SSH (`22`) and Nagios (`8080`) are restricted via Terraform Security Group strictly to `my_ip_cidr` (`/32`), with input validation rejecting `0.0.0.0/0`.
* **Authenticated Nagios UI:** Enforces HTTP Basic Authentication (`use_authentication=1` + bcrypt-hashed `/etc/nagios4/htpasswd.users`).
* **IMDSv2 Enforced:** EC2 metadata requires session tokens (`http_tokens = "required"`).
* **No Committed Secrets:** `.gitignore` excludes `terraform.tfvars`, `*.tfstate*`, `*.pem`/`id_*`, `ansible/hosts.ini`, and `ansible/vars.yml`.

---

## Cost Management & Cleanup (`terraform destroy`)

This deployment minimizes AWS charges by using a single `t3.micro` EC2 instance, a `16 GB` `gp3` root EBS volume (`delete_on_termination = true`), and the Default VPC (no NAT Gateways or Load Balancers). Note that AWS charges **\$0.005/hour** for in-use public IPv4 addresses even on Free Tier accounts, plus standard `t3.micro` compute charges if outside Free Tier limits.

When finished testing, tear down all AWS resources to stop charges:
```bash
cd terraform
terraform destroy
```
Type `yes` when prompted to delete the EC2 instance, Security Group, and Key Pair.
