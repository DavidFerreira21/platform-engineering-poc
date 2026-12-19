locals {
  registry_path = "${var.config_root}/common.yaml"
  registry      = yamldecode(fileexists(local.registry_path) ? file(local.registry_path) : "{}")
  directory     = try(local.registry.entities[var.entity].configDirectory, var.entity)
  # A identidade técnica pode continuar no state; apenas esta parte do caminho muda.
  safe_directory = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", local.directory)) && try(local.directory == tostring(local.directory), false)
  paths = [
    "${var.config_root}/${var.stack}.yaml",
    "${var.config_root}/${local.directory}/${var.stack}.yaml",
    "${var.config_root}/${local.directory}/${var.environment}/${var.stack}.yaml",
  ]

  source_paths = local.safe_directory ? [for path in local.paths : path if fileexists(path)] : []

  # Cada documento fornece um objeto. A decodificação preserva os tipos do YAML.
  layers = [for path in local.source_paths : merge({}, yamldecode(file(path)))]

  # Objetos são mesclados recursivamente. Os demais valores são substituídos.
  merged = provider::deepmerge::mergo({}, local.layers...)
}
