import type { ApprovalRequest } from '$lib/api/types';

export const approvals: ApprovalRequest[] = [
  {
    id: 'approval-001',
    title: 'prod database deletion',
    requester: 'kanadome',
    resourceType: 'DatabaseInstance',
    resourceName: 'app-prod',
    environment: 'prod',
    status: 'Pending',
    createdAt: '2026-06-11 13:05',
  },
];
