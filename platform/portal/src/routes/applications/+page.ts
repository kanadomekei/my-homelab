import { getScenario, listApplications } from '$lib/api/mock-client';

export async function load({ url }) {
  const scenario = getScenario(url.searchParams);
  return {
    scenario,
    applications: await listApplications(scenario),
  };
}
