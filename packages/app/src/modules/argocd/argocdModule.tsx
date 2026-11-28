import {
  EntityCardBlueprint,
  EntityContentBlueprint,
} from '@backstage/plugin-catalog-react/alpha';
import { compatWrapper, convertLegacyPlugin } from '@backstage/core-compat-api';
import {
  ArgocdDeploymentLifecycle,
  ArgocdDeploymentSummary,
  argocdPlugin,
  isArgocdConfigured,
} from '@backstage-community/plugin-redhat-argocd';

const argocdSummaryCard = EntityCardBlueprint.make({
  name: 'argocd',
  params: {
    filter: isArgocdConfigured,
    loader: async () => compatWrapper(<ArgocdDeploymentSummary />),
  },
});

const argocdContent = EntityContentBlueprint.make({
  name: 'argocd',
  params: {
    path: '/argocd',
    title: 'Argo CD',
    group: 'deployment',
    filter: isArgocdConfigured,
    loader: async () => compatWrapper(<ArgocdDeploymentLifecycle />),
  },
});

// convertLegacyPlugin also registers the legacy plugin's API factories
// (argoCDApiRef, argoCDInstanceApiRef) in the new frontend system.
export const argocdModule = convertLegacyPlugin(argocdPlugin, {
  extensions: [argocdSummaryCard, argocdContent],
});
