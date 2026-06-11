import {
  getScenario,
  listApplications,
  listActivities,
  listApprovals,
  listComputeInstances,
  listDatabases,
} from '$lib/api/mock-client';

export async function load({ url }) {
  const scenario = getScenario(url.searchParams);
  const [applications, databases, computeInstances, approvals, activities] = await Promise.all([
    listApplications(scenario),
    listDatabases(scenario),
    listComputeInstances(scenario),
    listApprovals(scenario),
    listActivities(scenario),
  ]);

  return {
    scenario,
    applications,
    databases,
    computeInstances,
    approvals,
    activities,
  };
}
