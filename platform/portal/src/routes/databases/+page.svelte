<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import { statusTone } from '$lib/utils/status';
  import { Filter, MoreVertical, Plus, RefreshCcw, Search } from '@lucide/svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
</script>

<ConsoleShell active="Databases">
  <section class="space-y-6">
    <div class="flex items-start justify-between">
      <div>
        <h1 class="text-2xl font-semibold tracking-normal">Databases</h1>
        <p class="mt-1 text-sm text-slate-500">データベースインスタンスの一覧です。</p>
      </div>
      <div class="flex gap-3">
        <a
          class="inline-flex h-10 items-center justify-center gap-2 rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)] px-4 text-sm font-medium shadow-sm hover:bg-slate-50"
          href="/databases/branches/new"
        >
          <Plus class="size-4" />
          Create Branch
        </a>
        <a
          class="inline-flex h-10 items-center justify-center gap-2 rounded-[var(--radius-control)] border border-transparent bg-[var(--color-primary)] px-4 text-sm font-medium text-white shadow-sm hover:bg-[var(--color-primary-hover)]"
          href="/databases/new"
        >
          <Plus class="size-4" />
          Create Database
        </a>
      </div>
    </div>

    <div class="flex gap-3">
      <div
        class="flex h-10 w-72 items-center gap-2 rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)] px-3 text-sm text-[var(--color-text-muted)] shadow-sm"
      >
        <Search class="size-4" />
        <span>データベースを検索...</span>
      </div>
      <Button variant="secondary">エンジン: すべて</Button>
      <Button variant="secondary">ステータス: すべて</Button>
      <Button variant="secondary">
        <Filter class="size-4" />
        フィルタ
      </Button>
      <Button variant="secondary" size="icon" aria-label="Refresh databases">
        <RefreshCcw class="size-4" />
      </Button>
    </div>

    <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
      <table class="w-full text-left text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500">
          <tr>
            <th class="px-5 py-4 font-medium">Name</th>
            <th class="px-5 py-4 font-medium">Engine</th>
            <th class="px-5 py-4 font-medium">Version</th>
            <th class="px-5 py-4 font-medium">Runtime</th>
            <th class="px-5 py-4 font-medium">Environment</th>
            <th class="px-5 py-4 font-medium">Status</th>
            <th class="px-5 py-4 font-medium">Created</th>
            <th class="px-5 py-4 text-right font-medium">Actions</th>
          </tr>
        </thead>
        <tbody>
          {#each data.databases.data as database}
            <tr class="border-t border-slate-100">
              <td class="px-5 py-4 font-semibold text-blue-700"><a href={`/databases/${database.name}`}>{database.name}</a></td>
              <td class="px-5 py-4">{database.engine}</td>
              <td class="px-5 py-4">{database.version}</td>
              <td class="px-5 py-4">{database.runtime}</td>
              <td class="px-5 py-4">{database.environment}</td>
              <td class="px-5 py-4">
                <StatusBadge tone={statusTone(database.status)} label={database.status} />
              </td>
              <td class="px-5 py-4">{database.createdAt}</td>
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
