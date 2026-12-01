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
  description = "Host entry to place inside ansible/inventory/hosts.ini"
  value       = "portfolio-ec2 ansible_host=${aws_instance.portfolio_server.public_ip} ansible_user=ubuntu ansible_ssh_private_key_file=${trimsuffix(var.ssh_public_key_path, ".pub")}"
}
