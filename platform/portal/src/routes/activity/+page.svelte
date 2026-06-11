<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
</script>

<ConsoleShell active="Activity">
  <section class="space-y-6">
    <div>
      <h1 class="text-2xl font-semibold tracking-normal">Activity</h1>
      <p class="mt-1 text-sm text-slate-500">操作履歴と監査イベントの一覧です。</p>
    </div>

    <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
      <table class="w-full text-left text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500">
          <tr>
            <th class="px-5 py-4 font-medium">Time</th>
            <th class="px-5 py-4 font-medium">Actor</th>
            <th class="px-5 py-4 font-medium">Action</th>
            <th class="px-5 py-4 font-medium">Resource Type</th>
            <th class="px-5 py-4 font-medium">Resource</th>
            <th class="px-5 py-4 font-medium">Environment</th>
            <th class="px-5 py-4 font-medium">Result</th>
          </tr>
        </thead>
        <tbody>
          {#each data.activities.data as activity}
            <tr class="border-t border-slate-100">
              <td class="px-5 py-4">{activity.time}</td>
              <td class="px-5 py-4">{activity.actor}</td>
              <td class="px-5 py-4">{activity.action}</td>
              <td class="px-5 py-4">{activity.resourceType}</td>
              <td class="px-5 py-4 font-medium">{activity.resource}</td>
              <td class="px-5 py-4">{activity.environment}</td>
              <td class="px-5 py-4">
                <StatusBadge tone={activity.result === 'failed' ? 'danger' : 'success'} label={activity.result} />
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    </div>
  </section>
</ConsoleShell>
