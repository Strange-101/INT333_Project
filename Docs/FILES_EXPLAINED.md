# All Project Files Explained in Simple Words

Think of the whole project like opening a shop:
1. **Terraform** rents the building, sets up the locks/doors (firewall), and hands you the keys and address (IP).
2. **Ansible** paints the walls, installs the display shelves (**Nginx**), packs your products locally (**Vite build**), and puts them in the shop.
3. **Nagios** acts like the 24/7 security guard watching the shop door and checking every minute that the lights are on and your actual website is showing.

---

## Part 1: Terraform Files (`terraform/`) — Building the AWS Server

| File | What it does in simple words |
| :--- | :--- |
| `terraform/providers.tf` | Tells Terraform: *"I want to talk to AWS"* (using the official `hashicorp/aws` plugin) and automatically adds project tags (`Project = devops-portfolio`, `ManagedBy = Terraform`) to everything created. |
| `terraform/variables.tf` | Declares all customizable settings (AWS region, EC2 size `t3.micro`, your IP address, SSH key path, Nagios port `8080`, disk size `16 GB`). Also blocks `0.0.0.0/0` for `my_ip_cidr` so you can't accidentally expose SSH/Nagios to the whole internet. |
| `terraform/terraform.tfvars.example` | A safe sample file showing what values you need to fill in. |
| `terraform/terraform.tfvars` | **Your private local settings** (your real `my_ip_cidr` and region). Ignored by Git so your IP isn't pushed publicly. |
| `terraform/main.tf` | The main blueprint that actually creates things on AWS:<br>1. Finds the existing **Default VPC** (saves money, no extra network setup).<br>2. Finds the latest official **Ubuntu 24.04 LTS** image from Canonical.<br>3. Uploads your SSH public key (`~/.ssh/id_ed25519.pub`) to AWS.<br>4. Creates the **Security Group (Firewall)**: Port `22` (SSH) & Port `8080` (Nagios) open **only to your IP**, Port `80` (Website) open **to everyone**.<br>5. Launches one `t3.micro` **EC2 instance** with a 16 GB disk and IMDSv2 metadata security. |
| `terraform/outputs.tf` | Prints the useful results after creation: `instance_id`, `public_ip`, `portfolio_url`, `nagios_url`, `ssh_command`, and the exact `ansible_inventory_line` you paste into Ansible. |
| `terraform/terraform.tfstate` | Terraform's memory file (auto-created, ignored by Git). Records the exact IDs of the EC2 instance and firewall it created so `terraform destroy` knows what to delete later. |

---

## Part 2: Ansible Files (`ansible/`) — Setting Up the Server & Website

### A. Configuration, Inventory & Secrets

| File | What it does in simple words |
| :--- | :--- |
| `ansible/ansible.cfg` | Default settings for Ansible: tells it where the server list (`inventory/hosts.ini`) and roles (`roles/`) live, disables annoying `.retry` files, and speeds up SSH (`pipelining = True`). |
| `ansible/inventory/hosts.ini.example` | A sample server list showing the format Ansible expects. |
| `ansible/inventory/hosts.ini` | **Your real server list** (ignored by Git). Contains the EC2 public IP, SSH username (`ubuntu`), and private key (`~/.ssh/id_ed25519`) so Ansible knows where and how to log in. |
| `ansible/group_vars/all.yml.example` | A sample variables file showing where the Nagios admin username and password go. |
| `ansible/group_vars/all.yml` | **Your private Nagios login credentials** (ignored by Git). Stores `nagios_admin_user` and your strong `nagios_admin_password` so passwords are never hardcoded in playbooks. |

### B. Playbooks (`ansible/playbooks/`) — The Recipes You Run

| File | What it does in simple words |
| :--- | :--- |
| `ansible/playbooks/site.yml` | **The master playbook.** Runs everything from start to finish in order: `common` → `nginx` → `deploy-portfolio.yml` → `configure-nagios.yml`. Run this once on a fresh server and the whole project is ready. |
| `ansible/playbooks/deploy-portfolio.yml` | Runs only the `portfolio` role. Use this whenever you edit your React portfolio and want to push the update to EC2 without touching Nginx or Nagios configs. |
| `ansible/playbooks/configure-nagios.yml` | Loads `../group_vars/all.yml` and runs only the `nagios` role. Use this if you change Nagios settings or your Nagios password. |

### C. Roles (`ansible/roles/`) — Reusable Building Blocks

#### 1. `common` Role (Basic Server Utilities)
| File | What it does in simple words |
| :--- | :--- |
| `roles/common/tasks/main.yml` | Updates Ubuntu's package list (`apt update`) and installs basic tools (`curl`, `ca-certificates`, `rsync`, `unzip`). Node.js is **not** installed on EC2 because the React build happens locally. |

#### 2. `nginx` Role (Web Server Setup)
| File | What it does in simple words |
| :--- | :--- |
| `roles/nginx/defaults/main.yml` | Sets default values: web folder `/var/www/portfolio`, port `80`, site name `portfolio`. |
| `roles/nginx/templates/portfolio.conf.j2` | Blueprint for Nginx's website config: listens on port `80`, serves files from `/var/www/portfolio`, adds basic security headers, caches `/assets/`, and falls back to `/index.html` for React routing. |
| `roles/nginx/tasks/main.yml` | Installs `nginx`, creates `/var/www/portfolio` owned by `www-data`, removes Nginx's default welcome page, copies our `portfolio.conf`, tests config with `nginx -t`, and makes sure Nginx runs on boot. |
| `roles/nginx/handlers/main.yml` | Runs `systemctl reload nginx` **only when** Nginx config files actually changed. |

#### 3. `portfolio` Role (Build & Deploy React App)
| File | What it does in simple words |
| :--- | :--- |
| `roles/portfolio/defaults/main.yml` | Points to `portfolio/client`, sets `VITE_BASE_PATH=/` (root URL), and targets `/var/www/portfolio` on EC2. |
| `roles/portfolio/tasks/main.yml` | 1. Runs `npm ci` and `VITE_BASE_PATH=/ npm run build` **on your local laptop**.<br>2. Checks that `dist/index.html` exists.<br>3. Uses `rsync` (`synchronize`) to copy only changed production files from `dist/` into `/var/www/portfolio/` on EC2 with proper permissions (`www-data`, `0755`/`0644`).<br>4. Confirms Nginx is running. |

---

## Part 3: Nagios Files (`ansible/roles/nagios/`) — Monitoring & Dashboard

Nagios Core runs on **Apache2 (port `8080`)** instead of Nginx (port `80`) so that stopping Nginx during failure testing does **not** shut down the Nagios dashboard.

| File | What it does in simple words |
| :--- | :--- |
| `roles/nagios/defaults/main.yml` | Sets defaults: Nagios web port `8080`, password file `/etc/nagios4/htpasswd.users`, check URL `http://127.0.0.1/`, and expected HTML text `"Kunal Mahore"`. |
| `roles/nagios/tasks/main.yml` | 1. Checks your `nagios_admin_password` is at least 10 characters and not the placeholder.<br>2. Sets Apache to port `8080` *before* installing Apache so it never clashes with Nginx on port `80`.<br>3. Installs `nagios4`, `nagios4-cgi`, `monitoring-plugins`, `apache2`, and `apache2-utils`.<br>4. Enables Apache CGI module, disables Apache's default port-80 site, enables our port-8080 Nagios site, turns on Nagios authentication (`use_authentication=1`), and hashes your password with bcrypt into `/etc/nagios4/htpasswd.users`.<br>5. Deploys our monitoring checks file, validates both Apache (`apache2ctl configtest`) and Nagios (`nagios4 -v`), and ensures both services start on boot. |
| `roles/nagios/handlers/main.yml` | Reloads/restarts Apache2 when web UI configs change, and validates (`nagios4 -v`) before reloading Nagios4 when monitoring rules change. |
| `roles/nagios/templates/ports.conf.j2` | Tells Apache2: *"Listen on port `8080` only"* (written to `/etc/apache2/ports.conf`). |
| `roles/nagios/templates/nagios4-vhost.conf.j2` | Creates Apache's port-`8080` website and redirects `http://<IP>:8080/` straight to `/nagios4/`. |
| `roles/nagios/templates/nagios4-apache.conf.j2` | Connects Apache to Nagios's web interface (`/nagios4`) and forces every visitor to log in using HTTP Basic Auth (`htpasswd.users`). |
| `roles/nagios/templates/portfolio-monitoring.cfg.j2` | **The heart of Nagios monitoring** (deployed to `/etc/nagios4/conf.d/portfolio-monitoring.cfg`). Defines:<br>• **Host (`portfolio-server`):** Pings `127.0.0.1` (`check-host-alive`).<br>• **Check 1 (`Portfolio HTTP Availability`):** Runs `check_http` on port `80` `/` to confirm HTTP `200 OK` (turns `CRITICAL` if Nginx stops).<br>• **Check 2 (`Portfolio Content Check`):** Runs `check_http -s "Kunal Mahore"` to confirm your actual portfolio page is served.<br>• **Check 3 (`Nginx Service`):** Runs `check_procs -c 1: -C nginx` to confirm at least 1 `nginx` process is running.<br>• Checks run every **1 minute** (`check_interval 1`, `retry_interval 1`, `max_check_attempts 2`), so failures show up within 1–2 minutes. |

---

## Bonus: Supporting Root Files

| File | What it does in simple words |
| :--- | :--- |
| `portfolio/client/vite.config.js` | Updated `base` to `process.env.VITE_BASE_PATH || '/WEB_PORTFOLIO/'` so Ansible can build for `/` on EC2 while GitHub Pages still uses `/WEB_PORTFOLIO/`. |
| `.github/workflows/deploy.yml` | Existing GitHub Pages workflow updated to build from `./portfolio/client` so GitHub Pages keeps working. |
| `.gitignore` | Blocks sensitive or generated files (`terraform.tfvars`, `*.tfstate*`, `hosts.ini`, `all.yml`, `*.pem`, `node_modules/`, `dist/`) from ever being committed to Git. |
| `README.md` | Full technical documentation of architecture, setup, security, and cost cleanup. |
| `DEMO_GUIDE.md` | Quick commands for stopping/starting EC2, switching Wi-Fi IPs, and presenting the live demo. |
