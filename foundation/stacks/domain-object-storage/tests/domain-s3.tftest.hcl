mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  entity      = "contoso-bank"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "892639601999"
  domain      = "faturas"
  part        = "pci"
  reference   = "default"
}

run "faturas_pci" {
  command = plan

  variables {
    domain    = "faturas"
    part      = "pci"
    reference = "default"
  }

  assert {
    condition     = output.bucket_name == "iacd-892639601999-${substr(sha256(jsonencode(["contoso-bank", "uat", "faturas", "pci", "object-storage", "default"])), 0, 32)}"
    error_message = "Nome ou identidade do bucket divergente."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/contoso-bank/uat/domains/faturas/pci/object-storage/default/bucket-name"
      "region"      = "/platform/contoso-bank/uat/domains/faturas/pci/object-storage/default/region"
    })
    error_message = "Bridge não deve herdar os aliases históricos de Faturas."
  }
}

run "faturas_non_pci" {
  command = plan

  variables {
    domain    = "faturas"
    part      = "non-pci"
    reference = "default"
  }

  assert {
    condition     = output.bucket_name == "iacd-892639601999-${substr(sha256(jsonencode(["contoso-bank", "uat", "faturas", "non-pci", "object-storage", "default"])), 0, 32)}"
    error_message = "Nome ou identidade do bucket divergente."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/contoso-bank/uat/domains/faturas/non-pci/object-storage/default/bucket-name"
      "region"      = "/platform/contoso-bank/uat/domains/faturas/non-pci/object-storage/default/region"
    })
    error_message = "Bridge não deve herdar os aliases históricos de Faturas."
  }

  assert {
    condition     = output.bucket_name != run.faturas_pci.bucket_name
    error_message = "Domínio, parte ou referência concorrente herdou o mesmo bucket."
  }
}

run "faturas_extra" {
  command = plan

  variables {
    domain    = "faturas"
    part      = "non-pci"
    reference = "relatorios"
  }

  assert {
    condition     = output.bucket_name == "iacd-892639601999-${substr(sha256(jsonencode(["contoso-bank", "uat", "faturas", "non-pci", "object-storage", "relatorios"])), 0, 32)}"
    error_message = "Nome ou identidade do bucket divergente."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/contoso-bank/uat/domains/faturas/non-pci/object-storage/relatorios/bucket-name"
      "region"      = "/platform/contoso-bank/uat/domains/faturas/non-pci/object-storage/relatorios/region"
    })
    error_message = "Bridge não deve herdar os aliases históricos de Faturas."
  }

  assert {
    condition     = output.bucket_name != run.faturas_non_pci.bucket_name
    error_message = "Domínio, parte ou referência concorrente herdou o mesmo bucket."
  }
}

run "invalid_part" {
  command = plan
  variables {
    part = "shared"
  }
  expect_failures = [var.part]
}

run "invalid_reference" {
  command = plan
  variables {
    reference = "../foreign"
  }
  expect_failures = [var.reference]
}

run "reject_unregistered_domain" {
  command = plan
  variables {
    domain = "domain-unregistered"
  }
  expect_failures = [var.part]
}

run "reject_disabled_capability" {
  command = plan
  override_module {
    target = module.domain_capabilities
    outputs = {
      allowed = {
        objectStorage = { pci = false, non-pci = true }
        database      = { pci = false, non-pci = true }
      }
    }
  }
  expect_failures = [var.part]
}
