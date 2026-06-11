<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import { Boxes, Database, Monitor, UserRoundCheck } from '@lucide/svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();

  const cards = $derived([
    { label: 'Apps', value: data.applications.data.length, icon: Boxes, delta: '+1 今週' },
    { label: 'Databases', value: data.databases.data.length, icon: Database, delta: '+1 今週' },
    { label: 'Compute', value: data.computeInstances.data.length, icon: Monitor, delta: '±0 今週' },
    { label: 'Pending approvals', value: data.approvals.data.length, icon: UserRoundCheck, delta: '±0 未処理' },
  ]);
</script>

<ConsoleShell active="Overview">
  <section class="space-y-6">
    <div>
      <h1 class="text-2xl font-semibold tracking-normal">Overview</h1>
      <p class="mt-1 text-sm text-slate-500">プロジェクトの概要と最近のアクティビティを確認できます。</p>
    </div>

    <div class="grid grid-cols-4 gap-4">
      {#each cards as card}
        {@const Icon = card.icon}
        <div
          class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm"
        >
          <div class="flex items-center justify-between text-sm font-medium">
            <span>{card.label}</span>
            <Icon class="size-5 text-[var(--color-primary)]" />
          </div>
          <div class="mt-4 text-3xl font-semibold">{card.value}</div>
          <div class="mt-2 text-sm text-emerald-700">{card.delta}</div>
        </div>
      {/each}
    </div>

    <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
      <div class="flex items-center justify-between border-b border-[var(--color-border)] px-5 py-4">
        <h2 class="font-semibold">最近のアクティビティ</h2>
        <a class="text-sm font-medium text-blue-700" href="/activity">すべてのアクティビティを表示</a>
      </div>
      <table class="w-full text-left text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500">
          <tr>
            <th class="px-5 py-3 font-medium">時間</th>
            <th class="px-5 py-3 font-medium">アクター</th>
            <th class="px-5 py-3 font-medium">アクション</th>
            <th class="px-5 py-3 font-medium">リソース</th>
            <th class="px-5 py-3 font-medium">結果</th>
          </tr>
        </thead>
        <tbody>
          {#each data.activities.data as activity}
            <tr class="border-t border-slate-100">
              <td class="px-5 py-3">{activity.time}</td>
              <td class="px-5 py-3">{activity.actor}</td>
              <td class="px-5 py-3">{activity.action}</td>
              <td class="px-5 py-3">{activity.resource}</td>
              <td class="px-5 py-3">
                <StatusBadge tone={activity.result === 'failed' ? 'danger' : 'success'} label={activity.result} />
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    </div>
  </section>
</ConsoleShell>
