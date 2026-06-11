<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import { statusTone } from '$lib/utils/status';
  import { ExternalLink, Filter, MoreVertical, Plus, RefreshCcw, Search } from '@lucide/svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
</script>

<ConsoleShell active="Applications">
  <section class="space-y-6">
    <div class="flex items-start justify-between">
      <div>
        <h1 class="text-2xl font-semibold tracking-normal">Applications</h1>
        <p class="mt-1 text-sm text-slate-500">公開アプリケーションと preview app の一覧です。</p>
      </div>
      <Button variant="primary">
        <Plus class="size-4" />
        Create Application
      </Button>
    </div>

    <div class="flex gap-3">
      <div
        class="flex h-10 w-72 items-center gap-2 rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)] px-3 text-sm text-[var(--color-text-muted)] shadow-sm"
      >
        <Search class="size-4" />
        <span>アプリケーションを検索...</span>
      </div>
      <Button variant="secondary">環境: すべて</Button>
      <Button variant="secondary">
        <Filter class="size-4" />
        フィルタ
      </Button>
      <Button variant="secondary" size="icon" aria-label="Refresh applications">
        <RefreshCcw class="size-4" />
      </Button>
    </div>

    <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
      <table class="w-full text-left text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500">
          <tr>
            <th class="px-5 py-4 font-medium">Name</th>
            <th class="px-5 py-4 font-medium">Runtime</th>
            <th class="px-5 py-4 font-medium">Environment</th>
            <th class="px-5 py-4 font-medium">Status</th>
            <th class="px-5 py-4 font-medium">URL</th>
            <th class="px-5 py-4 font-medium">Databases</th>
            <th class="px-5 py-4 text-right font-medium">Actions</th>
          </tr>
        </thead>
        <tbody>
          {#each data.applications.data as app}
            <tr class="border-t border-slate-100">
              <td class="px-5 py-4 font-semibold text-blue-700">{app.name}</td>
              <td class="px-5 py-4">{app.runtime}</td>
              <td class="px-5 py-4">{app.environment}</td>
              <td class="px-5 py-4">
                <StatusBadge tone={statusTone(app.status)} label={app.status} />
              </td>
              <td class="px-5 py-4">
                <a class="inline-flex items-center gap-1 text-blue-700" href={app.url}>
                  Open
                  <ExternalLink class="size-3.5" />
                </a>
              </td>
              <td class="px-5 py-4">{app.databaseRefs.join(', ')}</td>
              <td class="px-5 py-4 text-right">
                <button class="inline-grid size-8 place-items-center rounded-md hover:bg-slate-50">
                  <MoreVertical class="size-4" />
                </button>
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    </div>
  </section>
</ConsoleShell>
