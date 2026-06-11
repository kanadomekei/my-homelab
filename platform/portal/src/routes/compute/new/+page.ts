import { getScenario } from '$lib/api/mock-client';

export async function load({ url }) {
  return {
    scenario: getScenario(url.searchParams),
  };
}
