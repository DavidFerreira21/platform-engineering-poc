mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  bucket_name = "contoso-bank-uat-111122223333-cartoes-faturas"
}

run "private_and_encrypted" {
  command = apply # Provider simulado; nenhuma chamada à AWS.

  assert {
    condition = (
      aws_s3_bucket.this.force_destroy == false &&
      aws_s3_bucket_public_access_block.this.block_public_acls &&
      aws_s3_bucket_public_access_block.this.block_public_policy &&
      aws_s3_bucket_public_access_block.this.ignore_public_acls &&
      aws_s3_bucket_public_access_block.this.restrict_public_buckets
    )
    error_message = "O bucket deve bloquear acesso público e preservar objetos em destroy."
  }

  assert {
    condition = (
      one(aws_s3_bucket_ownership_controls.this.rule).object_ownership == "BucketOwnerEnforced" &&
      one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    )
    error_message = "O bucket deve desabilitar ACLs e criptografar com SSE-S3."
  }

  assert {
    condition = jsondecode(aws_s3_bucket_policy.tls_only.policy).Statement == [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = ["arn:aws:s3:::${var.bucket_name}", "arn:aws:s3:::${var.bucket_name}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
    error_message = "A bucket policy deve conter somente a negação de transporte inseguro."
  }
}
