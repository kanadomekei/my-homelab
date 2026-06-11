import {
  getScenario,
  listActivities,
  listApprovals,
  listComputeInstances,
  listDatabases,
} from '$lib/api/mock-client';

export async function load({ url }) {
  const scenario = getScenario(url.searchParams);
  const [databases, computeInstances, approvals, activities] = await Promise.all([
    listDatabases(scenario),
    listComputeInstances(scenario),
    listApprovals(scenario),
    listActivities(scenario),
  ]);

  return {
    scenario,
    databases,
    computeInstances,
    approvals,
    activities,
  };
}
