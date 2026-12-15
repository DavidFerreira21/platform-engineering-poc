output "bucket_name" {
  description = "Nome do bucket privado."
  value       = aws_s3_bucket.this.bucket
}
