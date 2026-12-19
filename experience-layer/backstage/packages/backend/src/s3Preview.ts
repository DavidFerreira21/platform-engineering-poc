import { createBackendModule } from '@backstage/backend-plugin-api';
import { createTemplateAction } from '@backstage/plugin-scaffolder-node';
import { scaffolderActionsExtensionPoint } from '@backstage/plugin-scaffolder-node';

import { renderObjectStorageProposal } from './objectStorageProposal';

export const s3PreviewModule = createBackendModule({
  pluginId: 'scaffolder',
  moduleId: 'poc-s3-preview',
  register(reg) {
    reg.registerInit({
      deps: { scaffolder: scaffolderActionsExtensionPoint },
      async init({ scaffolder }) {
        scaffolder.addActions(createTemplateAction({
          id: 'poc:s3:preview',
          description: 'Renderiza somente uma proposta de S3 privado, sem Git, Kubernetes ou AWS.',
          supportsDryRun: true,
          schema: {
            input: {
              entity: z => z.string(),
              environment: z => z.string(),
              domain: z => z.string(),
              part: z => z.enum(['pci', 'non-pci']),
              reference: z => z.string(),
            },
            output: { proposal: z => z.string() },
          },
          async handler(ctx) {
            ctx.output('proposal', renderObjectStorageProposal(ctx.input));
          },
        }));
      },
    });
  },
});

