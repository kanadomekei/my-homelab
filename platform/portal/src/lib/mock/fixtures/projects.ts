import type { Project, Tenant } from '$lib/api/types';

export const tenants: Tenant[] = [
  {
    id: 'kanadome',
    name: 'kanadome',
    kind: 'personal',
  },
];

export const projects: Project[] = [
  { id: 'blog', name: 'kanadome / blog', tenant: 'kanadome' },
  { id: 'lab', name: 'kanadome / lab', tenant: 'kanadome' },
];
