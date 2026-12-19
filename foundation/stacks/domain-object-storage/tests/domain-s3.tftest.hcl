mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  entity      = "entity-a"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "111122223333"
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
    condition     = output.bucket_name == "iacd-111122223333-${substr(sha256(jsonencode(["entity-a", "uat", "faturas", "pci", "object-storage", "default"])), 0, 32)}"
    error_message = "Nome ou identidade do bucket divergente."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/entity-a/uat/domains/faturas/pci/object-storage/default/bucket-name"
      "region"      = "/platform/entity-a/uat/domains/faturas/pci/object-storage/default/region"
    })
    error_message = "Bridge não deve herdar os aliases históricos de Faturas."
  }
}

run "compras_pci" {
  command = plan

  variables {
    domain    = "compras"
    part      = "pci"
    reference = "default"
  }

  assert {
    condition     = output.bucket_name == "iacd-111122223333-${substr(sha256(jsonencode(["entity-a", "uat", "compras", "pci", "object-storage", "default"])), 0, 32)}"
    error_message = "Nome ou identidade do bucket divergente."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/entity-a/uat/domains/compras/pci/object-storage/default/bucket-name"
      "region"      = "/platform/entity-a/uat/domains/compras/pci/object-storage/default/region"
    })
    error_message = "Bridge não deve herdar os aliases históricos de Faturas."
  }

  assert {
    condition     = output.bucket_name != run.faturas_pci.bucket_name
    error_message = "Domínio, parte ou referência concorrente herdou o mesmo bucket."
  }
}

run "compras_non_pci" {
  command = plan

  variables {
    domain    = "compras"
    part      = "non-pci"
    reference = "default"
  }

  assert {
    condition     = output.bucket_name == "iacd-111122223333-${substr(sha256(jsonencode(["entity-a", "uat", "compras", "non-pci", "object-storage", "default"])), 0, 32)}"
    error_message = "Nome ou identidade do bucket divergente."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/entity-a/uat/domains/compras/non-pci/object-storage/default/bucket-name"
      "region"      = "/platform/entity-a/uat/domains/compras/non-pci/object-storage/default/region"
    })
    error_message = "Bridge não deve herdar os aliases históricos de Faturas."
  }

  assert {
    condition     = output.bucket_name != run.compras_pci.bucket_name
    error_message = "Domínio, parte ou referência concorrente herdou o mesmo bucket."
  }
}

run "compras_extra" {
  command = plan

  variables {
    domain    = "compras"
    part      = "non-pci"
    reference = "relatorios"
  }

  assert {
    condition     = output.bucket_name == "iacd-111122223333-${substr(sha256(jsonencode(["entity-a", "uat", "compras", "non-pci", "object-storage", "relatorios"])), 0, 32)}"
    error_message = "Nome ou identidade do bucket divergente."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/entity-a/uat/domains/compras/non-pci/object-storage/relatorios/bucket-name"
      "region"      = "/platform/entity-a/uat/domains/compras/non-pci/object-storage/relatorios/region"
    })
    error_message = "Bridge não deve herdar os aliases históricos de Faturas."
  }

  assert {
    condition     = output.bucket_name != run.compras_non_pci.bucket_name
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
