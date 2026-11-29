import { SignInPage } from '@backstage/core-components';
import {
  createFrontendModule,
  githubAuthApiRef,
} from '@backstage/frontend-plugin-api';
import {
  SignInPageBlueprint,
  type SignInPageProps,
} from '@backstage/plugin-app-react';

// GitHub is the only way in; there is no guest option. The backend maps the
// GitHub username to a catalog User of the same name and refuses anyone else.
export function GitHubSignInPage(props: SignInPageProps) {
  return (
    <SignInPage
      {...props}
      provider={{
        id: 'github-auth-provider',
        title: 'GitHub',
        message: 'Sign in with your GitHub account',
        apiRef: githubAuthApiRef,
      }}
    />
  );
}

const githubSignInPage = SignInPageBlueprint.make({
  params: {
    loader: async () => GitHubSignInPage,
  },
});

export const signInModule = createFrontendModule({
  pluginId: 'app',
  extensions: [githubSignInPage],
});
