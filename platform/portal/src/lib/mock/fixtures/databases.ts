import type { DatabaseBranch, DatabaseInstance } from '$lib/api/types';

export const databaseInstances: DatabaseInstance[] = [
  {
    name: 'app-main',
    projectId: 'blog',
    environment: 'dev',
    engine: 'PostgreSQL',
    runtime: 'postgres-cloudnativepg',
    version: '16.3',
    status: 'Healthy',
    size: 'small',
    storageGiB: 10,
    branchCount: 1,
    createdAt: '2026-06-09 14:32',
    connectionSecretName: 'app-main-app',
  },
  {
    name: 'mysql-smoke',
    projectId: 'blog',
    environment: 'dev',
    engine: 'MySQL',
    runtime: 'mysql-percona',
    version: '8.4.2',
    status: 'Ready',
    size: 'small',
    storageGiB: 10,
    branchCount: 0,
    createdAt: '2026-06-10 10:11',
    connectionSecretName: 'mysql-smoke-app',
  },
  {
    name: 'app-prod',
    projectId: 'blog',
    environment: 'prod',
    engine: 'PostgreSQL',
    runtime: 'postgres-cloudnativepg',
    version: '16.3',
    status: 'Provisioning',
    size: 'medium',
    storageGiB: 50,
    branchCount: 0,
    createdAt: '2026-06-11 09:20',
    connectionSecretName: 'app-prod-app',
  },
];

export const databaseBranches: DatabaseBranch[] = [
  {
    name: 'app-main-preview-42',
    parentDatabase: 'app-main',
    projectId: 'blog',
    environment: 'preview',
    mode: 'SchemaOnly',
    status: 'Ready',
    ttlHours: 24,
    createdAt: '2026-06-10 09:45',
  },
];
