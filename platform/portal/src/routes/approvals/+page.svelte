<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import { statusTone } from '$lib/utils/status';
  import { Check, X } from '@lucide/svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
</script>

<ConsoleShell active="Approvals">
  <section class="space-y-6">
    <div>
      <h1 class="text-2xl font-semibold tracking-normal">Approvals</h1>
      <p class="mt-1 text-sm text-slate-500">prod 変更や危険操作の承認待ちを確認します。</p>
    </div>

    <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
      <table class="w-full text-left text-sm">
        <thead class="bg-slate-50 text-xs text-slate-500">
          <tr>
            <th class="px-5 py-4 font-medium">Title</th>
            <th class="px-5 py-4 font-medium">Requester</th>
            <th class="px-5 py-4 font-medium">Resource</th>
            <th class="px-5 py-4 font-medium">Environment</th>
            <th class="px-5 py-4 font-medium">Status</th>
            <th class="px-5 py-4 font-medium">Created</th>
            <th class="px-5 py-4 text-right font-medium">Decision</th>
          </tr>
        </thead>
        <tbody>
          {#each data.approvals.data as approval}
            <tr class="border-t border-slate-100">
              <td class="px-5 py-4 font-semibold">{approval.title}</td>
              <td class="px-5 py-4">{approval.requester}</td>
              <td class="px-5 py-4">{approval.resourceType} / {approval.resourceName}</td>
              <td class="px-5 py-4">{approval.environment}</td>
              <td class="px-5 py-4">
                <StatusBadge tone={statusTone(approval.status === 'Pending' ? 'Provisioning' : 'Ready')} label={approval.status} />
              </td>
              <td class="px-5 py-4">{approval.createdAt}</td>
              <td class="px-5 py-4">
                <div class="flex justify-end gap-2">
                  <Button variant="secondary" size="sm">
                    <Check class="size-3.5" />
                    Approve
                  </Button>
                  <Button variant="danger" size="sm">
                    <X class="size-3.5" />
                    Reject
                  </Button>
                </div>
              </td>
            </tr>
          {/each}
        </tbody>
      </table>
    </div>
  </section>
</ConsoleShell>
