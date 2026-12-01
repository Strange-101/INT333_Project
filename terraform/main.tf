# Look up the existing Default VPC in the chosen AWS region
# Using the Default VPC avoids creating NAT Gateways or extra networking costs.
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
  # Running Nagios on port 8080 keeps it isolated from Nginx on port 80,
  # so stopping Nginx during failure testing does not lock out the Nagios UI.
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
