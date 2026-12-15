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
}

run "uat_application_bucket" {
  command = plan

  assert {
    condition     = output.bucket_name == "entity-a-uat-111122223333-cartoes-faturas" && output.region == "us-east-1"
    error_message = "O contrato deve expor o nome estável do bucket do domínio e a região."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      "bucket-name" = "/platform/entity-a/uat/object-storage/bucket-name"
      "region"      = "/platform/entity-a/uat/object-storage/region"
    })
    error_message = "O Bridge deve publicar apenas nome do bucket e região no prefixo da stack."
  }
}
