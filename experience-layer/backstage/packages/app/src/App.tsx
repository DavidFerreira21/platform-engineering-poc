import { SignInPage } from '@backstage/core-components';
import { githubAuthApiRef } from '@backstage/core-plugin-api';
import { createFrontendModule } from '@backstage/frontend-plugin-api';
import { SignInPageBlueprint } from '@backstage/plugin-app-react';
import { createApp } from '@backstage/frontend-defaults';
import catalogPlugin from '@backstage/plugin-catalog/alpha';
import { navModule } from './modules/nav';
import { homeModule } from './modules/home';

const productionSignIn = createFrontendModule({
  pluginId: 'app',
  extensions: [
    SignInPageBlueprint.make({
      params: {
        loader: async () => props => (
          <SignInPage
            {...props}
            provider={{
              id: 'github-auth-provider',
              title: 'GitHub',
              message: 'Entre com a conta GitHub cadastrada para o laboratório.',
              apiRef: githubAuthApiRef,
            }}
          />
        ),
      },
    }),
  ],
});

export default createApp({
  features: [
    catalogPlugin,
    navModule,
    homeModule,
    ...(process.env.NODE_ENV === 'production' ? [productionSignIn] : []),
  ],
});
