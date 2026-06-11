import { getScenario, listApprovals } from '$lib/api/mock-client';

export async function load({ url }) {
  const scenario = getScenario(url.searchParams);
  return {
    scenario,
    approvals: await listApprovals('pending-approval'),
  };
}
