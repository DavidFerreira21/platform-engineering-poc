import { createBackend } from '@backstage/backend-defaults';
import { s3PreviewModule } from './s3Preview';
import { previewPolicyModule } from './previewPolicy';

if (process.env.NODE_ENV !== 'development') {
  throw new Error('Este portal é apenas para desenvolvimento local.');
}

const backend = createBackend();
backend.add(import('@backstage/plugin-app-backend'));
backend.add(import('@backstage/plugin-auth-backend'));
backend.add(import('@backstage/plugin-auth-backend-module-guest-provider'));
backend.add(import('@backstage/plugin-catalog-backend'));
backend.add(import('@backstage/plugin-catalog-backend-module-scaffolder-entity-model'));
backend.add(import('@backstage/plugin-catalog-backend-module-logs'));
backend.add(import('@backstage/plugin-permission-backend'));
backend.add(previewPolicyModule);
backend.add(import('@backstage/plugin-scaffolder-backend'));
backend.add(s3PreviewModule);
backend.add(import('@backstage/plugin-search-backend'));
backend.add(import('@backstage/plugin-search-backend-module-catalog'));
backend.add(import('@backstage/plugin-user-settings-backend'));
backend.start();
