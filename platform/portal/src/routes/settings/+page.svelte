<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
</script>

<ConsoleShell active="Settings">
  <section class="space-y-6">
    <div>
      <h1 class="text-2xl font-semibold tracking-normal">Settings</h1>
      <p class="mt-1 text-sm text-slate-500">Project / Environment と namespace の対応を確認します。</p>
    </div>

    <div class="grid grid-cols-[360px_1fr] gap-5">
      <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
        <h2 class="font-semibold">Projects</h2>
        <div class="mt-4 space-y-3">
          {#each data.projects.data as project}
            <div class="rounded-md border border-slate-200 p-3">
              <div class="font-medium">{project.name}</div>
              <div class="mt-1 text-xs text-slate-500">tenant: {project.tenant}</div>
            </div>
          {/each}
        </div>
      </div>

      <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
        <table class="w-full text-left text-sm">
          <thead class="bg-slate-50 text-xs text-slate-500">
            <tr>
              <th class="px-5 py-4 font-medium">Environment</th>
              <th class="px-5 py-4 font-medium">Namespace</th>
              <th class="px-5 py-4 font-medium">Purpose</th>
              <th class="px-5 py-4 font-medium">Policy</th>
            </tr>
          </thead>
          <tbody>
            {#each data.environments.data as environment}
              <tr class="border-t border-slate-100">
                <td class="px-5 py-4 font-semibold">{environment.name}</td>
                <td class="px-5 py-4 font-mono text-xs">{environment.namespace}</td>
                <td class="px-5 py-4">{environment.purpose}</td>
                <td class="px-5 py-4">
                  <StatusBadge tone={environment.name === 'prod' ? 'warning' : 'success'} label={environment.name === 'prod' ? 'approval required' : 'self-service'} />
                </td>
              </tr>
            {/each}
          </tbody>
        </table>
      </div>
    </div>
  </section>
</ConsoleShell>
