<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import { statusTone } from '$lib/utils/status';
  import { MoreVertical, Plus, RefreshCcw, Search } from '@lucide/svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
</script>

<ConsoleShell active="Compute">
  <section class="space-y-6">
    <div class="flex items-start justify-between">
      <div>
        <h1 class="text-2xl font-semibold tracking-normal">Compute</h1>
        <p class="mt-1 text-sm text-slate-500">仮想マシンインスタンスの一覧です。</p>
      </div>
      <a
        class="inline-flex h-10 items-center justify-center gap-2 rounded-[var(--radius-control)] border border-transparent bg-[var(--color-primary)] px-4 text-sm font-medium text-white shadow-sm hover:bg-[var(--color-primary-hover)]"
        href="/compute/new"
      >
        <Plus class="size-4" />
        Create VM
      </a>
    </div>

    <div class="flex gap-3">
      <div
        class="flex h-10 w-72 items-center gap-2 rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)] px-3 text-sm text-[var(--color-text-muted)] shadow-sm"
      >
        <Search class="size-4" />
        <span>VM を検索...</span>
      </div>
      <Button variant="secondary">ステータス: すべて</Button>
      <Button variant="secondary">電源状態: すべて</Button>
      <Button variant="secondary" size="icon" aria-label="Refresh compute instances">
        <RefreshCcw class="size-4" />
      </Button>
    </div>

    <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
      <table class="w-full text-left text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500">
          <tr>
            <th class="px-5 py-4 font-medium">Name</th>
            <th class="px-5 py-4 font-medium">Image</th>
            <th class="px-5 py-4 font-medium">Size</th>
            <th class="px-5 py-4 font-medium">Power</th>
            <th class="px-5 py-4 font-medium">LAN IP</th>
            <th class="px-5 py-4 font-medium">VM Ready</th>
            <th class="px-5 py-4 font-medium">SSH Ready</th>
            <th class="px-5 py-4 text-right font-medium">Actions</th>
          </tr>
        </thead>
        <tbody>
          {#each data.computeInstances.data as instance}
            <tr class="border-t border-slate-100">
              <td class="px-5 py-4 font-semibold text-blue-700">{instance.name}</td>
              <td class="px-5 py-4">{instance.image}</td>
              <td class="px-5 py-4">{instance.size}</td>
              <td class="px-5 py-4">
                <StatusBadge tone={instance.power === 'Running' ? 'success' : 'neutral'} label={instance.power} />
              </td>
              <td class="px-5 py-4">{instance.lanIp}</td>
              <td class="px-5 py-4">
                <StatusBadge tone={statusTone(instance.status)} label={String(instance.vmReady)} />
              </td>
              <td class="px-5 py-4">
                <StatusBadge tone={instance.sshReady ? 'success' : 'warning'} label={String(instance.sshReady)} />
              </td>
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
