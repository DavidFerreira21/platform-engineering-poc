mock_provider "aws" {}

variables {
  prefix = "/platform/contoso-bank/uat/network"
  parameters = {
    "vpc-id"                = "vpc-1234"
    "web-nonpci-subnet-ids" = "subnet-a,subnet-b,subnet-c"
  }
}

run "disabled_by_default" {
  command = plan

  assert {
    condition     = length(aws_ssm_parameter.this) == 0
    error_message = "Bridge desligado não cria parâmetros."
  }
}

run "publish_selected_parameters" {
  command = apply
  variables {
    enabled = true
  }

  assert {
    condition     = length(aws_ssm_parameter.this) == 2
    error_message = "Somente chaves selecionadas devem ser gerenciadas."
  }

  assert {
    condition     = aws_ssm_parameter.this["vpc-id"].name == "/platform/contoso-bank/uat/network/vpc-id" && aws_ssm_parameter.this["vpc-id"].value == "vpc-1234" && aws_ssm_parameter.this["vpc-id"].type == "String"
    error_message = "Nome, tipo ou valor incorreto."
  }
}

run "update_and_remove_key" {
  command = apply
  variables {
    enabled = true
    parameters = {
      "vpc-id" = "vpc-5678"
    }
  }

  assert {
    condition     = length(aws_ssm_parameter.this) == 1 && aws_ssm_parameter.this["vpc-id"].value == "vpc-5678"
    error_message = "Mudança do mapa deve atualizar o valor e remover a chave descontinuada."
  }
}

run "disable_removes_parameters" {
  command = apply
  variables {
    enabled = false
  }

  assert {
    condition     = length(aws_ssm_parameter.this) == 0
    error_message = "Desabilitar deve remover os parâmetros do state."
  }
}

run "invalid_relative_key" {
  command = plan
  variables {
    enabled = true
    parameters = {
      "../prod/password" = "invalid"
    }
  }

  expect_failures = [var.parameters]
}

run "invalid_prefix" {
  command = plan
  variables {
    prefix = "/platform/contoso-bank/uat/network/"
  }
  expect_failures = [var.prefix]
}
