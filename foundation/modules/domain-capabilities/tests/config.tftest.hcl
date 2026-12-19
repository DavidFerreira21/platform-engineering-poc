variables {
  entity      = "contoso-bank"
  environment = "uat"
  domain      = "faturas"
  account_id  = "892639601999"
  region      = "us-east-1"
}

run "read_versioned_faturas_baseline" {
  command = plan
  assert {
    condition = alltrue([
      output.allowed.objectStorage.pci, output.allowed.objectStorage["non-pci"],
      output.allowed.database.pci, output.allowed.database["non-pci"]
    ])
    error_message = "Faturas não resolveu as capacidades da configuração UAT."
  }
}

run "reject_unknown_domain" {
  command = plan
  variables {
    domain = "domain-unregistered"
  }
  assert {
    condition     = alltrue([for cfg in values(output.allowed) : !cfg.pci && !cfg["non-pci"]])
    error_message = "Domínio sem configuração nunca deve receber permissão."
  }
}

run "reject_foreign_account" {
  command = plan
  variables {
    account_id = "111122223333"
  }
  assert {
    condition     = alltrue([for cfg in values(output.allowed) : !cfg.pci && !cfg["non-pci"]])
    error_message = "Uma conta divergente nunca deve receber permissão."
  }
}

run "reject_path_outside_registry" {
  command = plan
  variables {
    domain = "../faturas"
  }
  assert {
    condition     = alltrue([for cfg in values(output.allowed) : !cfg.pci && !cfg["non-pci"]])
    error_message = "Caminhos não canônicos jamais habilitam capacidade."
  }
}
