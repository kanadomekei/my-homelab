import type { Application } from '$lib/api/types';

export const applications: Application[] = [
  {
    name: 'blog-web',
    projectId: 'blog',
    environment: 'dev',
    runtime: 'container',
    status: 'Ready',
    url: 'https://blog-dev.lan.kanadome.com',
    databaseRefs: ['app-main'],
    createdAt: '2026-06-11 12:10',
  },
  {
    name: 'worker-preview',
    projectId: 'blog',
    environment: 'preview',
    runtime: 'function',
    status: 'Provisioning',
    url: 'https://worker-pr-42.lan.kanadome.com',
    databaseRefs: ['app-main-preview-42'],
    createdAt: '2026-06-11 14:44',
  },
];
