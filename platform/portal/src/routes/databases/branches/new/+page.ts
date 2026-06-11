import { getScenario, listDatabases } from '$lib/api/mock-client';

export async function load({ url }) {
  const scenario = getScenario(url.searchParams);
  return {
    scenario,
    databases: await listDatabases(scenario),
  };
}
