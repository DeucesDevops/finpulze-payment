variable "my_ip" {
  description = "CIDR allowed to open SSH (port 22). Example: 203.0.113.10/32. Set this in terraform.tfvars, which is gitignored."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.my_ip))
    error_message = "my_ip must be a CIDR block, for example 203.0.113.10/32."
  }
}

variable "ssh_public_key" {
  description = "Public key material for aws_key_pair. Paste the contents of a .pub file, never a private key."
  type        = string

  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521) ", var.ssh_public_key))
    error_message = "ssh_public_key must be an OpenSSH public key line, not a private key."
  }
}

variable "key_name" {
  description = "Name of the EC2 key pair."
  type        = string
  default     = "finpulze-key"
}

variable "backup_bucket_name" {
  description = "Globally unique name for the private Postgres backup bucket."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.backup_bucket_name))
    error_message = "backup_bucket_name must be a valid lowercase S3 bucket name."
  }
}

variable "instance_type" {
  description = "EC2 instance type. The project target is t3.micro."
  type        = string
  default     = "t3.micro"
}
