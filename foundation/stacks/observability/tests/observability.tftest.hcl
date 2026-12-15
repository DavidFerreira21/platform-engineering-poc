mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }
}

variables {
  entity      = "entity-a"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "111122223333"
}

run "separate_private_storage_and_bridge" {
  command = plan

  assert {
    condition = tomap(output.bucket_names) == tomap({
      loki  = "entity-a-uat-111122223333-observability-loki"
      tempo = "entity-a-uat-111122223333-observability-tempo"
    })
    error_message = "Loki e Tempo precisam de buckets separados."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      for key in ["amp-workspace-id", "amp-remote-write-url", "loki-bucket-name", "tempo-bucket-name", "region"] :
      key => "/platform/entity-a/uat/observability/${key}"
    })
    error_message = "O Bridge deve publicar somente o contrato de observabilidade."
  }
}
