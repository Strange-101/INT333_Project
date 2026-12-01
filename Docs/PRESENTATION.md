# DevOps Project Presentation Deck

> Formatted as slide-by-slide Markdown (`---` separates slides). You can copy directly into PowerPoint / Google Slides, or render directly with **Marp** / **Slidev**.

---

## Slide 1: Title Slide

# Automated Website Deployment & Monitoring
### Using Terraform, Ansible, Nginx, and Nagios Core

* **Course:** B.Tech Computer Science & Engineering (DevOps Project)
* **Presenter:** Kunal Mahore
* **Cloud & OS:** AWS EC2 (Ubuntu 24.04 LTS)
* **Core Pillars:** Infrastructure as Code • Configuration Management • Continuous Monitoring

---

## Slide 2: Problem Statement & Objectives

### Why Manual Deployment Fails
* Clicking through the AWS Console is slow, error-prone, and hard to reproduce.
* Manual SSH package installs lead to configuration drift across environments.
* Without active monitoring, website outages go unnoticed until users complain.

### Project Objectives
1. **Automate infrastructure provisioning** reproducibly using **Terraform**.
2. **Automate server setup & app deployment** idempotently using **Ansible**.
3. **Serve a production React + Vite build** cleanly using **Nginx**.
4. **Continuously monitor availability, content, and service health** using **Nagios Core**.
5. **Prove real failure detection and recovery** via a live outage test.

---

## Slide 3: DevOps Stack & Engineering Choices

| Layer | Tool | Role in Pipeline |
| :--- | :--- | :--- |
| **Cloud Compute** | AWS EC2 (`t3.micro`, Ubuntu 24.04) | Virtual server hosting web & monitoring |
| **Infrastructure as Code** | Terraform (`hashicorp/aws`) | Provisions Key Pair, Security Group, EC2 |
| **Configuration Management** | Ansible (`site.yml` + 4 roles) | Configures OS, Nginx, app deploy, Nagios |
| **Web Server** | Nginx (`:80`) | Serves optimized static `dist/` bundle |
| **Monitoring & UI** | Nagios Core 4 + Apache2 (`:8080`) | Health checks + authenticated dashboard |

### Key Engineering Decisions
* **Local build (`delegate_to: localhost`):** Vite builds `dist/` locally; only static assets sync via `rsync` → **no Node.js needed on EC2**.
* **Configurable Vite `base`:** `VITE_BASE_PATH=/` for EC2 root hosting while keeping `/WEB_PORTFOLIO/` intact for GitHub Pages.

---

## Slide 4: End-to-End Architecture

```text
[ Local Control Machine ]
   ├── Terraform ────────────────────────▶ Provisions AWS EC2, Security Group & Key Pair
   └── Ansible (site.yml)
         ├── Build React+Vite (VITE_BASE_PATH=/) ──▶ dist/
         └── rsync + SSH ───────────────────────────▶ [ AWS EC2 Ubuntu 24.04 ]
                                                         ├── Nginx (:80, Public)
                                                         │     └── Serves /var/www/portfolio
                                                         └── Nagios Core 4 + Apache2 (:8080, My IP)
                                                               ├── Host Check (ping)
                                                               ├── HTTP Availability (:80 /)
                                                               ├── Content Check ("Kunal Mahore")
                                                               └── Nginx Process Check (check_procs)
```

> **Why Port `8080` (Apache) for Nagios?** Isolating Nagios from Nginx (`:80`) ensures the monitoring dashboard stays **online** even when Nginx is stopped during failure testing.

---

## Slide 5: Infrastructure as Code — Terraform (`terraform/`)

* **Dynamic AMI Lookup (`data "aws_ami"`):** Fetches the latest Canonical Ubuntu 24.04 LTS AMI automatically—no hardcoded AMI IDs.
* **Cost-Conscious Networking:** Uses the region's Default VPC (zero NAT Gateways or Load Balancers) + `16 GB gp3` EBS (`delete_on_termination = true`).
* **Strict Security Group Rules:**
  * Port `22` (SSH) → Restricted to `my_ip_cidr` (`/32`, validation rejects `0.0.0.0/0`).
  * Port `80` (HTTP) → `0.0.0.0/0` (public portfolio).
  * Port `8080` (Nagios) → Restricted to `my_ip_cidr` (`/32`).
* **Metadata Hardening:** Enforces **IMDSv2** (`http_tokens = "required"`).
* **Outputs Bridge:** Exports `public_ip` and `ansible_inventory_line` directly for Ansible.

**Lifecycle:** `terraform init` → `validate` → `plan` → `apply` → `destroy`

---

## Slide 6: Configuration Management & Deployment — Ansible (`ansible/`)

Modular role-based design orchestrated by `playbooks/site.yml`:

1. **`common` role:** Updates `apt` cache (`cache_valid_time: 3600`) and installs `curl`, `rsync`, `unzip`.
2. **`nginx` role:** Installs Nginx, removes default site, deploys templated `portfolio.conf.j2` (SPA fallback + `/assets/` caching), validates with `nginx -t`, enables service at boot.
3. **`portfolio` role (`deploy-portfolio.yml`):**
   * Runs `npm ci` and `VITE_BASE_PATH=/ npm run build` locally.
   * Syncs `dist/` → `/var/www/portfolio/` via `rsync` (`checksum: true`, `delete: true`, `www-data:www-data`).
4. **`nagios` role (`configure-nagios.yml`):** Pre-configures Apache on `:8080`, installs Nagios 4 + plugins, sets bcrypt auth (`htpasswd`), validates `apache2ctl configtest` & `nagios4 -v`, and starts services.

* **Idempotency Proven:** Re-running `site.yml` or `deploy-portfolio.yml` without changes reports **`changed=0`**.

---

## Slide 7: Continuous Monitoring — Nagios Core 4

Configured in `portfolio-monitoring.cfg.j2` (`/etc/nagios4/conf.d/portfolio-monitoring.cfg`):

| Check | Plugin Used | What It Verifies |
| :--- | :--- | :--- |
| **1. Portfolio HTTP Availability** | `check_http -I 127.0.0.1 -p 80 -u /` | Nginx responds with `HTTP 200 OK`; catches refused connections & HTTP errors |
| **2. Portfolio Content Check** | `check_http ... -s "Kunal Mahore"` | Verifies actual portfolio HTML is served (not an empty/wrong page) |
| **3. Nginx Service** | `check_procs -c 1: -C nginx` | Confirms active `nginx` OS processes are running (`>= 1`) |
| **4. Host Availability** | `check-host-alive` (`check_ping`) | Verifies local host reachability |

* **Fast Detection Tuning:** `check_interval = 1`, `retry_interval = 1`, `max_check_attempts = 2`.
* **Architectural Note:** Because Nagios runs on the same EC2 instance (`127.0.0.1`), host ping cannot detect a full VM crash; in production, Nagios runs on a separate monitoring server.

---

## Slide 8: Security & Cost Management

### Security Controls Implemented
* **Network Layer:** AWS Security Group locks SSH (`22`) & Nagios (`8080`) strictly to admin `/32` IP.
* **Application Layer:** Nagios UI requires HTTP Basic Auth (`use_authentication=1` + bcrypt `htpasswd`, password >= 10 chars enforced by Ansible assertion).
* **Instance Layer:** SSH key-only auth (`Ed25519`) and **IMDSv2** required.
* **Repository Hygiene:** `.gitignore` blocks `terraform.tfvars`, `*.tfstate*`, `hosts.ini`, `all.yml`, and private keys.

### Cost Control
* Single `t3.micro` + `16 GB gp3` EBS + Default VPC (no NAT Gateways/ALBs).
* **Stop EC2** between demos (`aws ec2 stop-instances`) to pause compute & public IPv4 charges; **`terraform destroy`** after evaluation for **\$0** total cost.

---

## Slide 9: Live Failure & Recovery Demonstration

### Verified Outage & Recovery Workflow

1. **Healthy Baseline:**
   * Portfolio live at `http://<EC2_IP>/` (`HTTP 200 OK`)
   * Nagios Services: all 3 checks **OK** (`PROCS OK: 3 processes`, `HTTP OK: 200 OK`)
2. **Simulate Outage:**
   * Run `sudo systemctl stop nginx`
   * Nagios detects failure across retries (`SOFT` → `HARD CRITICAL`):
     * `Nginx Service` → `PROCS CRITICAL: 0 processes with command name 'nginx'`
     * `Portfolio HTTP Availability` → `Connection refused` (`CRITICAL`)
     * `Portfolio Content Check` → `Connection refused` (`CRITICAL`)
3. **Recovery:**
   * Run `sudo systemctl start nginx`
   * Within 1 check cycle, Nagios restores all 3 checks back to **OK** (`HARD`).

---

## Slide 10: Key Takeaways & Future Scope

### What This Project Demonstrates
* **Reproducible Infrastructure:** Complete destroy → recreate cycle verified end-to-end with `terraform apply` + `ansible-playbook playbooks/site.yml`.
* **Zero Manual Server Configuration:** 100% automated via idempotent Ansible roles.
* **Real Application-Level Monitoring:** Verifies live HTTP status, actual page content, and process health—not just ICMP ping.

### Future Production Enhancements
1. Move Nagios Core to a **separate dedicated monitoring EC2 instance** to eliminate single-host monitoring blind spots.
2. Add **HTTPS (TLS)** with a custom domain and Let's Encrypt (`Certbot`) on Nginx.
3. Store Terraform state remotely in an **Amazon S3 backend** with state locking.
