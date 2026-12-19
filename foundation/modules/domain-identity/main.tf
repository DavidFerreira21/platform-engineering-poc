terraform {
  required_version = ">= 1.10"
}

locals {
  # Only fixed kind and validated slugs, in this exact order. Tooling and policy
  # reproduce the compact JSON array, not a string joined with delimiters.
  digest        = substr(sha256(jsonencode([var.entity, var.environment, var.domain, var.part, var.kind, var.reference])), 0, 32)
  resource_path = "${var.entity}/${var.environment}/domains/${var.domain}/${var.part}/${var.kind}/${var.reference}"
}
