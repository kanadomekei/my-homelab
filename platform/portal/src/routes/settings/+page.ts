import { getScenario, listEnvironments, listProjects } from '$lib/api/mock-client';

export async function load({ url }) {
  const scenario = getScenario(url.searchParams);
  const [projects, environments] = await Promise.all([
    listProjects(scenario),
    listEnvironments(scenario),
  ]);

  return {
    scenario,
    projects,
    environments,
  };
}
