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
