import { createBackend } from '@backstage/backend-defaults';
import { s3PreviewModule } from './s3Preview';
import { previewPolicyModule } from './previewPolicy';

const localDevelopment = process.env.NODE_ENV === 'development';
const deployedPreview = process.env.NODE_ENV === 'production'
  && process.env.BACKSTAGE_PRODUCTION_PREVIEW === 'enabled';
if (!localDevelopment && !deployedPreview) {
  throw new Error('Use a entrada local ou o launcher de prévia publicada.');
}

const backend = createBackend();
backend.add(import('@backstage/plugin-app-backend'));
backend.add(import('@backstage/plugin-auth-backend'));
if (localDevelopment) {
  backend.add(import('@backstage/plugin-auth-backend-module-guest-provider'));
} else {
  backend.add(import('@backstage/plugin-auth-backend-module-github-provider'));
}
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
