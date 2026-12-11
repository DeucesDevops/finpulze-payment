output "public_ip" {
  description = "Elastic IP attached to the FinPulze instance. Point DuckDNS and SSH_HOST here."
  value       = aws_eip.finpulze.public_ip
}

output "eip_allocation_id" {
  description = "Allocation id of the Elastic IP."
  value       = aws_eip.finpulze.id
}

output "backup_bucket_name" {
  description = "Private S3 bucket that receives pg_dump uploads. Put this in S3_BUCKET on the server."
  value       = aws_s3_bucket.backups.bucket
}

output "instance_id" {
  description = "EC2 instance id. This is the CloudWatch alarm InstanceId dimension."
  value       = aws_instance.finpulze.id
}

output "security_group_id" {
  description = "Security group id. Store this in the GitHub secret AWS_SECURITY_GROUP_ID."
  value       = aws_security_group.finpulze.id
}

output "iam_role_arn" {
  description = "Instance role that can put and get objects in the backup bucket."
  value       = aws_iam_role.finpulze.arn
}

output "instance_profile_name" {
  description = "Instance profile attached to the EC2 instance."
  value       = aws_iam_instance_profile.finpulze.name
}

output "cpu_alarm_name" {
  description = "CloudWatch alarm that fires when CPU is above 80 percent."
  value       = aws_cloudwatch_metric_alarm.cpu_high.alarm_name
}

output "vpc_id" {
  description = "VPC id."
  value       = aws_vpc.finpulze.id
}

output "subnet_id" {
  description = "Public subnet id."
  value       = aws_subnet.public.id
}

output "key_pair_name" {
  description = "EC2 key pair name."
  value       = aws_key_pair.finpulze.key_name
}
