import type { Environment } from '$lib/api/types';

export const environments: Environment[] = [
  {
    name: 'dev',
    namespace: 't-kanadome-blog-dev',
    projectId: 'blog',
    tenantId: 'kanadome',
    purpose: 'development',
  },
  {
    name: 'preview',
    namespace: 't-kanadome-blog-preview',
    projectId: 'blog',
    tenantId: 'kanadome',
    purpose: 'preview',
  },
  {
    name: 'prod',
    namespace: 't-kanadome-blog-prod',
    projectId: 'blog',
    tenantId: 'kanadome',
    purpose: 'production',
  },
];
