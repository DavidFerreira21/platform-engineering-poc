# Preserva o bucket e seus controles ao migrar instalações anteriores.
removed {
  from = aws_s3_bucket.state

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_public_access_block.state

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_ownership_controls.state

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_versioning.state

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_server_side_encryption_configuration.state

  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_s3_bucket_policy.state

  lifecycle {
    destroy = false
  }
}
