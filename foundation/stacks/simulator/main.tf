module "configuration" {
  source      = "../../modules/configuration"
  config_root = var.config_root
  stack       = "network"
  entity      = "contoso-bank"
  environment = "uat"
}

resource "kubernetes_config_map_v1" "network" {
  metadata {
    name      = var.slot
    namespace = var.namespace
  }
  data = {
    "network.json" = jsonencode(module.configuration.values.network)
  }
}
