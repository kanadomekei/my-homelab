import type { MockResult, MockScenario } from '$lib/api/types';
import {
  activities,
  applications,
  approvals,
  computeInstances,
  connectionSecrets,
  databaseBranches,
  databaseInstances,
  environments,
  projects,
  tenants,
} from '$lib/mock/fixtures';

function result<T>(scenario: MockScenario, data: T): MockResult<T> {
  if (scenario === 'error') {
    return {
      scenario,
      data,
      error: 'Mock scenario error: API request failed',
    };
  }

  return { scenario, data };
}

export function getScenario(searchParams?: URLSearchParams): MockScenario {
  const value = searchParams?.get('scenario');
  if (value === 'empty' || value === 'error' || value === 'pending-approval') {
    return value;
  }
  return 'default';
}

export async function listTenants(scenario: MockScenario = 'default') {
  return result(scenario, scenario === 'empty' ? [] : tenants);
}

export async function listProjects(scenario: MockScenario = 'default') {
  return result(scenario, scenario === 'empty' ? [] : projects);
}

export async function listEnvironments(scenario: MockScenario = 'default') {
  return result(scenario, scenario === 'empty' ? [] : environments);
}

export async function listDatabases(scenario: MockScenario = 'default') {
  return result(scenario, scenario === 'empty' ? [] : databaseInstances);
}

export async function listDatabaseBranches(
  databaseName?: string,
  scenario: MockScenario = 'default',
) {
  const data = databaseName
    ? databaseBranches.filter((branch) => branch.parentDatabase === databaseName)
    : databaseBranches;
  return result(scenario, scenario === 'empty' ? [] : data);
}

export async function listComputeInstances(scenario: MockScenario = 'default') {
  return result(scenario, scenario === 'empty' ? [] : computeInstances);
}

export async function listApplications(scenario: MockScenario = 'default') {
  return result(scenario, scenario === 'empty' ? [] : applications);
}

export async function listActivities(scenario: MockScenario = 'default') {
  return result(scenario, scenario === 'empty' ? [] : activities);
}

export async function listApprovals(scenario: MockScenario = 'default') {
  const data =
    scenario === 'pending-approval'
      ? approvals
      : approvals.filter((approval) => approval.status === 'Pending');
  return result(scenario, scenario === 'empty' ? [] : data);
}

export async function getConnectionSecret(
  resourceName: string,
  scenario: MockScenario = 'default',
) {
  return result(
    scenario,
    connectionSecrets.find((secret) => secret.resourceName === resourceName) ?? null,
  );
}
