mock_provider "aws" {}

variables {
  enabled = true
  parameters = {
    "bucket-name" = "example-private-bucket"
  }
}

run "legacy_prefix_still_publishes" {
  command = plan

  variables {
    prefix = "/platform/contoso-bank/uat/faturas-s3"
  }

  assert {
    condition     = output.parameter_names["bucket-name"] == "/platform/contoso-bank/uat/faturas-s3/bucket-name"
    error_message = "O prefixo legado deve ser mantido."
  }
}

run "domain_prefix_is_part_scoped" {
  command = plan

  variables {
    prefix = "/platform/contoso-bank/uat/domains/compras/non-pci/object-storage/default"
  }

  assert {
    condition     = output.parameter_names["bucket-name"] == "/platform/contoso-bank/uat/domains/compras/non-pci/object-storage/default/bucket-name"
    error_message = "O parâmetro deve preservar o domínio, a parte e a referência."
  }
}

run "invalid_domain_part" {
  command = plan

  variables {
    prefix = "/platform/contoso-bank/uat/domains/compras/shared/object-storage/default"
  }

  expect_failures = [var.prefix]
}

run "invalid_domain_capability" {
  command = plan

  variables {
    prefix = "/platform/contoso-bank/uat/domains/compras/pci/compute/default"
  }

  expect_failures = [var.prefix]
}

run "invalid_domain_prefix_traversal" {
  command = plan

  variables {
    prefix = "/platform/contoso-bank/uat/domains/compras/pci/object-storage/../default"
  }

  expect_failures = [var.prefix]
}

run "invalid_domain_prefix_extra_segment" {
  command = plan

  variables {
    prefix = "/platform/contoso-bank/uat/domains/compras/pci/object-storage/default/suffix"
  }

  expect_failures = [var.prefix]
}
