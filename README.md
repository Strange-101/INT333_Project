# Automated Website Deployment and Monitoring Using Terraform, Ansible, and Nagios Core

A working DevOps project demonstrating **Infrastructure as Code (Terraform)**, **Configuration Management & Automated Deployment (Ansible)**, and **Continuous Monitoring (Nagios Core)** for a React 19 + Vite 8 personal portfolio website hosted on AWS EC2 (Ubuntu 24.04 LTS) with Nginx.

---

## Architecture Overview

```text
Local Portfolio Source (portfolio/client/)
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
* **Local Vite build (`delegate_to: localhost`):** Ansible builds `portfolio/client/dist/` locally and transfers only static production assets via `rsync`, avoiding installing Node.js on the production EC2 server.
* **Configurable Vite `base` path:** [portfolio/client/vite.config.js](portfolio/client/vite.config.js) uses `process.env.VITE_BASE_PATH || '/WEB_PORTFOLIO/'`, keeping GitHub Pages compatibility while allowing EC2 root deployment (`VITE_BASE_PATH=/`).
* **Nagios isolated on Apache port `8080`:** Nginx serves the portfolio on port `80`, while Nagios runs on Apache2 port `8080`. Stopping `nginx` during failure testing does **not** take down the Nagios dashboard.

---

## Repository Structure

```text
WEB_PORTFOLIO-main/
├── .github/workflows/deploy.yml          # Existing GitHub Pages CI/CD workflow
├── terraform/                            # AWS Infrastructure as Code
│   ├── providers.tf
│   ├── variables.tf
│   ├── main.tf
│   ├── outputs.tf
│   └── terraform.tfvars.example
├── ansible/                              # Configuration management & deployment
│   ├── ansible.cfg
│   ├── inventory/hosts.ini.example
│   ├── group_vars/all.yml.example
│   ├── playbooks/
│   │   ├── site.yml                      # Full end-to-end server, portfolio & Nagios setup
│   │   ├── deploy-portfolio.yml          # Standalone portfolio build & deploy playbook
│   │   └── configure-nagios.yml          # Standalone Nagios Core configuration playbook
│   └── roles/
│       ├── common/                       # System packages (curl, rsync, unzip)
│       ├── nginx/                        # Nginx installation, SPA config, validation
│       ├── portfolio/                    # Local Vite build & rsync deployment
│       └── nagios/                       # Nagios Core 4, Apache2 port 8080, auth & checks
├── portfolio/                            # React 19 + Vite 8 portfolio application
│   ├── client/
│   ├── kunalllGeneralCV.pdf
│   ├── KunalSpecialisedCV.pdf
│   └── README.md
├── screenshots/                          # Evidence screenshots from live testing
├── .gitignore                            # Excludes tfstate, tfvars, SSH keys, hosts.ini, all.yml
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
cp inventory/hosts.ini.example inventory/hosts.ini
# Paste the ansible_inventory_line from `terraform output` into inventory/hosts.ini

cp group_vars/all.yml.example group_vars/all.yml
# Set a strong nagios_admin_password (>= 10 characters) in group_vars/all.yml
```

Verify SSH + Ansible connectivity:
```bash
ansible webservers -m ping
```

---

### 3. Configure Server, Deploy Portfolio & Enable Nagios

Run the complete end-to-end playbook:
```bash
ansible-playbook playbooks/site.yml
```

You can also run individual stages independently:
* **Redeploy portfolio after frontend edits:**
  ```bash
  ansible-playbook playbooks/deploy-portfolio.yml
  ```
* **Reapply Nagios configuration changes:**
  ```bash
  ansible-playbook playbooks/configure-nagios.yml
  ```

All playbooks are idempotent—running them repeatedly produces `changed=0` when no source or config changes exist.

---

## Monitoring Checks Configured in Nagios

Nagios configuration is defined in [ansible/roles/nagios/templates/portfolio-monitoring.cfg.j2](ansible/roles/nagios/templates/portfolio-monitoring.cfg.j2) and validated with `nagios4 -v /etc/nagios4/nagios.cfg` before reloading:

1. **Portfolio HTTP Availability (`check_portfolio_http`):** Uses `check_http` against port `80` (`/`) to verify HTTP `200 OK` and detect socket/connection errors or HTTP failures.
2. **Portfolio Content Check (`check_portfolio_content`):** Uses `check_http -s "Kunal Mahore"` to verify the served HTML actually contains the portfolio title/author string rather than a blank or wrong page.
3. **Nginx Service (`check_nginx_procs`):** Uses `check_procs -c 1: -C nginx` to verify active `nginx` processes are running.
4. **Host Availability (`portfolio-server`):** Uses `check-host-alive` (`check_ping` on `127.0.0.1`).
   * *Architectural limitation:* Running Nagios on the same EC2 instance it monitors means a host ping only verifies local responsiveness; if the EC2 instance itself stops or crashes, Nagios goes down with it. In production, Nagios runs on an external monitoring server.

*Check timing:* `check_interval = 1`, `retry_interval = 1`, `max_check_attempts = 2` (1-minute units).

---

## Failure & Recovery Demonstration

1. Open the live portfolio at `http://<EC2_PUBLIC_IP>/` and Nagios dashboard at `http://<EC2_PUBLIC_IP>:8080/nagios4/` (log in as `nagiosadmin`).
2. Confirm `Portfolio HTTP Availability`, `Portfolio Content Check`, and `Nginx Service` show **OK** (green).
3. Stop Nginx on EC2:
   ```bash
   ssh -i ~/.ssh/id_ed25519 ubuntu@<EC2_PUBLIC_IP> "sudo systemctl stop nginx"
   ```
4. Wait 1–2 minutes and refresh Nagios **Services** → all three checks transition to **CRITICAL** (red).
5. Restart Nginx on EC2:
   ```bash
   ssh -i ~/.ssh/id_ed25519 ubuntu@<EC2_PUBLIC_IP> "sudo systemctl start nginx"
   ```
6. Wait 1–2 minutes and refresh Nagios **Services** → all three checks recover to **OK** (green).

### Suggested Evidence Screenshots (`screenshots/`)
* `screenshots/01-portfolio-live.png` — Portfolio running on EC2 via Nginx
* `screenshots/02-nagios-all-ok.png` — Nagios Services showing `OK` baseline
* `screenshots/03-nagios-failure-critical.png` — Nagios Services showing `CRITICAL` after stopping Nginx
* `screenshots/04-nagios-recovered-ok.png` — Nagios Services recovered to `OK` after starting Nginx

---

## Security Practices Implemented

* **Restricted Firewall Rules:** SSH (`22`) and Nagios (`8080`) are restricted via Terraform Security Group strictly to `my_ip_cidr` (`/32`), with input validation rejecting `0.0.0.0/0`.
* **Authenticated Nagios UI:** Enforces HTTP Basic Authentication (`use_authentication=1` + bcrypt-hashed `/etc/nagios4/htpasswd.users`).
* **IMDSv2 Enforced:** EC2 metadata requires session tokens (`http_tokens = "required"`).
* **No Committed Secrets:** `.gitignore` excludes `terraform.tfvars`, `*.tfstate*`, `*.pem`/`id_*`, `ansible/inventory/hosts.ini`, and `ansible/group_vars/all.yml`.

---

## Cost Management & Cleanup (`terraform destroy`)

This deployment minimizes AWS charges by using a single `t3.micro` EC2 instance, a `16 GB` `gp3` root EBS volume (`delete_on_termination = true`), and the Default VPC (no NAT Gateways or Load Balancers). Note that AWS charges **\$0.005/hour** for in-use public IPv4 addresses even on Free Tier accounts, plus standard `t3.micro` compute charges if outside Free Tier limits.

When finished testing and capturing screenshots, tear down all AWS resources to stop charges:
```bash
cd terraform
terraform destroy
```
Type `yes` when prompted to delete the EC2 instance, Security Group, and Key Pair.
