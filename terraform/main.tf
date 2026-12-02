# ==============================================================================
# Providers & Terraform Settings
# ==============================================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      ManagedBy   = "Terraform"
      Environment = "academic-demo"
    }
  }
}

# ==============================================================================
# Input Variables
# ==============================================================================

variable "aws_region" {
  description = "AWS region where the EC2 instance and security group will be created"
  type        = string
  default     = "ap-south-1"
}

variable "project_name" {
  description = "Project prefix used for resource naming and tags"
  type        = string
  default     = "devops-portfolio"
}

variable "instance_type" {
  description = "EC2 instance type (t3.micro or t2.micro recommended for low cost / Free Tier)"
  type        = string
  default     = "t3.micro"
}

variable "my_ip_cidr" {
  description = "Your public IPv4 address in CIDR notation (e.g., 203.0.113.25/32) for SSH and Nagios access"
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip_cidr, 0)) && !endswith(var.my_ip_cidr, "/0")
    error_message = "my_ip_cidr must be a valid CIDR block and must NOT be 0.0.0.0/0 for security."
  }
}

variable "ssh_public_key_path" {
  description = "Local path to your SSH public key file"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "nagios_port" {
  description = "TCP port used by Apache to serve the Nagios Core web dashboard (separate from Nginx port 80)"
  type        = number
  default     = 8080
}

variable "root_volume_size_gb" {
  description = "Root EBS volume size in GB (30 GB or less stays within AWS Free Tier limits)"
  type        = number
  default     = 16
}

# ==============================================================================
# Data Sources & Infrastructure Resources
# ==============================================================================

# Look up the existing Default VPC in the chosen AWS region
data "aws_vpc" "default" {
  default = true
}

# Look up the latest official Canonical Ubuntu 24.04 LTS (Noble) AMI
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical's official AWS account ID

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }
}

# Register your local SSH public key in AWS EC2
resource "aws_key_pair" "deployer" {
  key_name   = "${var.project_name}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

# Security Group acting as the virtual firewall for the EC2 instance
resource "aws_security_group" "web_and_monitoring" {
  name        = "${var.project_name}-sg"
  description = "Allow public HTTP for portfolio, and restrict SSH + Nagios to admin IP"
  vpc_id      = data.aws_vpc.default.id

  # 1. SSH access restricted to your IP address
  ingress {
    description = "SSH access from my IP only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  # 2. Public HTTP access for Nginx serving the React portfolio
  ingress {
    description = "Public HTTP access for portfolio website"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # 3. Nagios on port 8080 stays isolated from Nginx on port 80 during failure testing
  ingress {
    description = "Nagios dashboard access from my IP only"
    from_port   = var.nagios_port
    to_port     = var.nagios_port
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  # Allow all outbound traffic (required for apt updates and downloading packages)
  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-sg"
  }
}

# Provision the Ubuntu EC2 instance
resource "aws_instance" "portfolio_server" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  key_name                    = aws_key_pair.deployer.key_name
  vpc_security_group_ids      = [aws_security_group.web_and_monitoring.id]
  associate_public_ip_address = true

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size_gb
    delete_on_termination = true
  }

  # Enforce IMDSv2 for better EC2 metadata security
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = {
    Name = "${var.project_name}-server"
  }
}

# ==============================================================================
# Outputs
# ==============================================================================

output "instance_id" {
  description = "EC2 Instance ID"
  value       = aws_instance.portfolio_server.id
}

output "public_ip" {
  description = "Public IPv4 address of the EC2 instance"
  value       = aws_instance.portfolio_server.public_ip
}

output "public_dns" {
  description = "Public DNS hostname of the EC2 instance"
  value       = aws_instance.portfolio_server.public_dns
}

output "ami_id_used" {
  description = "Ubuntu AMI ID selected dynamically by Terraform"
  value       = data.aws_ami.ubuntu.id
}

output "portfolio_url" {
  description = "Public URL where Nginx will serve the portfolio"
  value       = "http://${aws_instance.portfolio_server.public_ip}"
}

output "nagios_url" {
  description = "Restricted URL where Nagios Core dashboard will be accessible"
  value       = "http://${aws_instance.portfolio_server.public_ip}:${var.nagios_port}/nagios4/"
}

output "ssh_command" {
  description = "Command to connect to the EC2 instance via SSH"
  value       = "ssh -i ${trimsuffix(var.ssh_public_key_path, ".pub")} ubuntu@${aws_instance.portfolio_server.public_ip}"
}

output "ansible_inventory_line" {
  description = "Host entry to place inside ansible/hosts.ini"
  value       = "portfolio-ec2 ansible_host=${aws_instance.portfolio_server.public_ip} ansible_user=ubuntu ansible_ssh_private_key_file=${trimsuffix(var.ssh_public_key_path, ".pub")}"
}
