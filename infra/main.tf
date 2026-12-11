data "aws_ami" "ubuntu_2404" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "architecture"
    values = ["amd64"]
  }
}

resource "aws_vpc" "finpulze" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "finpulze"
  }
}

resource "aws_internet_gateway" "finpulze" {
  vpc_id = aws_vpc.finpulze.id

  tags = {
    Name = "finpulze"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.finpulze.id
  cidr_block              = "10.20.1.0/24"
  map_public_ip_on_launch = true

  tags = {
    Name = "finpulze-public"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.finpulze.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.finpulze.id
  }

  tags = {
    Name = "finpulze-public"
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_key_pair" "finpulze" {
  key_name   = var.key_name
  public_key = var.ssh_public_key
}

resource "aws_security_group" "finpulze" {
  name        = "finpulze-sg"
  description = "SSH from operator IP, HTTP and HTTPS from anywhere. Port 8000 is not open."
  vpc_id      = aws_vpc.finpulze.id

  ingress {
    description = "SSH from the operator IP only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  ingress {
    description = "HTTP for Nginx and the Certbot challenge"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS for Nginx"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Outbound internet for package installs and image pulls"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "finpulze-sg"
  }
}

resource "aws_s3_bucket" "backups" {
  bucket = var.backup_bucket_name

  tags = {
    Name = "finpulze-backups"
  }
}

resource "aws_s3_bucket_versioning" "backups" {
  bucket = aws_s3_bucket.backups.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backups" {
  bucket = aws_s3_bucket.backups.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "backups" {
  bucket                  = aws_s3_bucket.backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "backups" {
  bucket = aws_s3_bucket.backups.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

data "aws_iam_policy_document" "backup_bucket_tls" {
  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.backups.arn,
      "${aws_s3_bucket.backups.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "backups" {
  bucket = aws_s3_bucket.backups.id
  policy = data.aws_iam_policy_document.backup_bucket_tls.json

  depends_on = [aws_s3_bucket_public_access_block.backups]
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "backup_objects" {
  statement {
    sid       = "ListBackupBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.backups.arn]
  }

  statement {
    sid = "PutGetBackupObjects"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
    ]
    resources = ["${aws_s3_bucket.backups.arn}/*"]
  }
}

resource "aws_iam_role" "finpulze" {
  name               = "finpulze-ec2"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy" "backup" {
  name   = "finpulze-backup-s3"
  role   = aws_iam_role.finpulze.id
  policy = data.aws_iam_policy_document.backup_objects.json
}

resource "aws_iam_instance_profile" "finpulze" {
  name = "finpulze-ec2"
  role = aws_iam_role.finpulze.name
}

resource "aws_instance" "finpulze" {
  ami                         = data.aws_ami.ubuntu_2404.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.finpulze.id]
  key_name                    = aws_key_pair.finpulze.key_name
  iam_instance_profile        = aws_iam_instance_profile.finpulze.name
  user_data                   = file("${path.module}/user_data.sh")
  associate_public_ip_address = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  depends_on = [aws_route_table_association.public]

  tags = {
    Name = "finpulze-payments"
  }
}

resource "aws_eip" "finpulze" {
  domain = "vpc"

  tags = {
    Name = "finpulze-eip"
  }
}

resource "aws_eip_association" "finpulze" {
  instance_id   = aws_instance.finpulze.id
  allocation_id = aws_eip.finpulze.id
}

resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  alarm_name          = "finpulze-cpu-high"
  alarm_description   = "FinPulze EC2 CPU utilization is above 80 percent"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 80

  dimensions = {
    InstanceId = aws_instance.finpulze.id
  }
}
