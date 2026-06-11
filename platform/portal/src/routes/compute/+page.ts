import { getScenario, listComputeInstances } from '$lib/api/mock-client';

export async function load({ url }) {
  const scenario = getScenario(url.searchParams);
  return {
    scenario,
    computeInstances: await listComputeInstances(scenario),
  };
}
