import { screen, waitFor } from '@testing-library/react';
import { githubAuthApiRef } from '@backstage/frontend-plugin-api';
import { renderInTestApp, TestApiProvider } from '@backstage/frontend-test-utils';
import { GitHubSignInPage } from './signInModule';

describe('GitHubSignInPage', () => {
  it('offers GitHub sign-in only, with no error', async () => {
    // Not signed in yet: the silent refresh finds no session.
    const getBackstageIdentity = jest.fn(async () => undefined);

    await renderInTestApp(
      <TestApiProvider apis={[[githubAuthApiRef, { getBackstageIdentity }]]}>
        <GitHubSignInPage onSignInSuccess={jest.fn()} />
      </TestApiProvider>,
      { config: { app: { title: 'Test' } } },
    );

    expect(await screen.findByText('GitHub')).toBeInTheDocument();
    expect(
      screen.getByText('Sign in with your GitHub account'),
    ).toBeInTheDocument();
    await waitFor(() => expect(getBackstageIdentity).toHaveBeenCalled());
    expect(screen.queryByText(/guest/i)).not.toBeInTheDocument();
    // The card shows a failed sign-in as plain text, e.g. "... is not a function".
    expect(document.body.textContent).not.toMatch(/error|failed|not a function/i);
  });
});
