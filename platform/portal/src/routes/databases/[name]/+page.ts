import {
  getConnectionSecret,
  getScenario,
  listActivities,
  listDatabaseBranches,
  listDatabases,
} from '$lib/api/mock-client';
import { error } from '@sveltejs/kit';

export async function load({ params, url }) {
  const scenario = getScenario(url.searchParams);
  const [databases, branches, activities, secret] = await Promise.all([
    listDatabases(scenario),
    listDatabaseBranches(params.name, scenario),
    listActivities(scenario),
    getConnectionSecret(params.name, scenario),
  ]);
  const database = databases.data.find((item) => item.name === params.name);

  if (!database) {
    error(404, 'Database not found');
  }

  return {
    scenario,
    database,
    branches,
    activities,
    secret,
  };
}
