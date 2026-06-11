import type { ConnectionSecret } from '$lib/api/types';

export const connectionSecrets: ConnectionSecret[] = [
  {
    resourceName: 'app-main',
    environment: 'dev',
    secretName: 'app-main-app',
    canReveal: true,
    requiresConfirmation: false,
    fields: {
      host: 'app-main-rw.db.svc.cluster.local',
      port: '5432',
      database: 'app_main',
      username: 'app_main_user',
      passwordMasked: '••••••••••••••••',
      uriMasked:
        'postgresql://app_main_user:••••••••@app-main-rw.db.svc.cluster.local:5432/app_main',
    },
  },
  {
    resourceName: 'app-prod',
    environment: 'prod',
    secretName: 'app-prod-app',
    canReveal: true,
    requiresConfirmation: true,
    fields: {
      host: 'app-prod-rw.db.svc.cluster.local',
      port: '5432',
      database: 'app_prod',
      username: 'app_prod_user',
      passwordMasked: '••••••••••••••••',
      uriMasked:
        'postgresql://app_prod_user:••••••••@app-prod-rw.db.svc.cluster.local:5432/app_prod',
    },
  },
];
