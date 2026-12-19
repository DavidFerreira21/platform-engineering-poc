variables {
  entity      = "contoso-bank"
  environment = "uat"
  account_id  = "111122223333"
  domain      = "faturas"
  part        = "pci"
  kind        = "object-storage"
  reference   = "default"
}

run "faturas_pci" {
  command = plan

  assert {
    condition = (
      length(output.bucket_name) <= 63 &&
      startswith(output.bucket_name, "iacd-111122223333-") &&
      output.bridge_prefix == "/platform/contoso-bank/uat/domains/faturas/pci/object-storage/default"
    )
    error_message = "O pedido não foi isolado pela tupla de domínio e parte."
  }
}

run "compras_pci" {
  command = plan

  variables {
    domain = "compras"
  }

  assert {
    condition = (
      output.bucket_name != run.faturas_pci.bucket_name &&
      output.bridge_prefix == "/platform/contoso-bank/uat/domains/compras/pci/object-storage/default"
    )
    error_message = "Compras não pode adotar bucket/state/Bridge de Faturas."
  }
}

run "compras_non_pci" {
  command = plan

  variables {
    domain = "compras"
    part   = "non-pci"
  }

  assert {
    condition = (
      output.bucket_name != run.compras_pci.bucket_name &&
      output.bridge_prefix != run.compras_pci.bridge_prefix
    )
    error_message = "As partes não podem compartilhar bucket nem parâmetros."
  }
}

run "compras_non_pci_extra" {
  command = plan

  variables {
    domain    = "compras"
    part      = "non-pci"
    reference = "relatorios"
  }

  assert {
    condition = (
      output.bucket_name != run.compras_non_pci.bucket_name &&
      output.bridge_prefix == "/platform/contoso-bank/uat/domains/compras/non-pci/object-storage/relatorios"
    )
    error_message = "Uma referência adicional não pode capturar a referência padrão."
  }
}

run "compras_db" {
  command = plan

  variables {
    domain    = "compras"
    part      = "non-pci"
    kind      = "database"
    reference = "relatorios"
  }

  assert {
    condition = (
      length(output.db_cluster_name) + length("-writer") <= 63 &&
      startswith(output.db_logical_name, "db_") &&
      output.db_cluster_name != run.compras_non_pci_extra.db_cluster_name &&
      output.bridge_prefix == "/platform/contoso-bank/uat/domains/compras/non-pci/database/relatorios"
    )
    error_message = "A capability de banco precisa de nomes e prefixo próprios."
  }
}

run "invalid_part" {
  command = plan

  variables {
    part = "default"
  }

  expect_failures = [var.part]
}
