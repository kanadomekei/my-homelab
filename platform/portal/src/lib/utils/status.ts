import type { ResourceStatus } from '$lib/api/types';

export function statusTone(status: ResourceStatus | 'Pending' | 'Approved' | 'Rejected') {
  if (status === 'Failed' || status === 'Rejected') return 'danger';
  if (status === 'Provisioning' || status === 'Updating' || status === 'Pending') return 'warning';
  if (status === 'Deleting') return 'neutral';
  return 'success';
}
