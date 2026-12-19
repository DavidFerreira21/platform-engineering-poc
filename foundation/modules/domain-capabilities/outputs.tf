output "allowed" {
  description = "Permissões por capacidade e parte, todas falsas se a configuração confiável for inválida."
  value = {
    for capability in local.capabilities : capability => {
      for part, fields in local.part_fields : part => local.valid && try(
        local.parts[part].declared == true && local.flags[capability][fields.cluster] == true,
        false
      )
    }
  }
}
