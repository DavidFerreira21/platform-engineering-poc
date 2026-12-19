import { createBackendModule } from '@backstage/backend-plugin-api';
import {
  AuthorizeResult,
  isPermission,
} from '@backstage/plugin-permission-common';
import { policyExtensionPoint } from '@backstage/plugin-permission-node/alpha';
import {
  createScaffolderActionConditionalDecision,
  scaffolderActionConditions,
} from '@backstage/plugin-scaffolder-backend/alpha';
import { actionExecutePermission } from '@backstage/plugin-scaffolder-common/alpha';

const previewPermissions = new Set([
  'catalog.entity.read',
  'catalog.location.read',
  'scaffolder.template.parameter.read',
  'scaffolder.template.step.read',
  'scaffolder.task.create',
  'scaffolder.task.read',
]);

export const previewPolicyModule = createBackendModule({
  pluginId: 'permission',
  moduleId: 'poc-preview',
  register(reg) {
    reg.registerInit({
      deps: { policy: policyExtensionPoint },
      async init({ policy }) {
        policy.setPolicy({
          async handle({ permission }, user) {
            const authorizedUser = process.env.NODE_ENV === 'development'
              ? 'user:development/guest'
              : `user:default/${process.env.BACKSTAGE_GITHUB_USER_NAME}`;
            if (user?.info.userEntityRef !== authorizedUser) {
              return { result: AuthorizeResult.DENY };
            }
            if (isPermission(permission, actionExecutePermission)) {
              return createScaffolderActionConditionalDecision(
                permission,
                scaffolderActionConditions.hasActionId({ actionId: 'poc:s3:preview' }),
              );
            }
            return {
              result: previewPermissions.has(permission.name)
                ? AuthorizeResult.ALLOW
                : AuthorizeResult.DENY,
            };
          },
        });
      },
    });
  },
});

