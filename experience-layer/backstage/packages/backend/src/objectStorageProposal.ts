// Only explicit, synthetic lab domains. This is input validation, not user authorization.
const labDomains = new Set(['dados', 'pagamentos']);
const slug = /^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/;

export function renderObjectStorageProposal(input: {
  entity: string;
  environment: string;
  domain: string;
  part: 'pci' | 'non-pci';
  reference: string;
}) {
  const { entity, environment, domain, part, reference } = input;
  if (entity !== 'contoso-bank' || environment !== 'uat' || !labDomains.has(domain)) {
    throw new Error('Use a entidade contoso-bank, ambiente uat e um domínio de exemplo registrado.');
  }
  if (part !== 'pci' && part !== 'non-pci') {
    throw new Error('Selecione a parte PCI ou Non-PCI.');
  }
  if (reference !== reference.trim() || !slug.test(reference)) {
    throw new Error('Use uma referência com letras minúsculas, números e hífens simples.');
  }
  const name = [entity, environment, domain, part, reference].join('--');
  if (name.length > 63) {
    throw new Error('A identidade da proposta deve ter até 63 caracteres.');
  }

  const proposal = {
    apiVersion: 'experience.iacstack.io/v1alpha1',
    kind: 'ObjectStorageProposal',
    metadata: { name },
    spec: { entity, environment, domain, part, reference, private: true, execution: 'preview-only' },
  };
  // JSON is directly inspectable and keeps the lab dependency-free at this boundary.
  return JSON.stringify(proposal, null, 2);
}

