<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import UiSelect from '$lib/components/ui/Select.svelte';
  import { ArrowLeft, GitBranch, Send } from '@lucide/svelte';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
  let source = $state('app-main');
  let ttl = $state('24');
  const databaseOptions = $derived(data.databases.data.map((database) => ({ value: database.name, label: database.name })));
</script>

<ConsoleShell active="Databases">
  <section class="max-w-5xl space-y-6">
    <div class="flex items-center gap-3">
      <a class="inline-grid size-9 place-items-center rounded-md border border-[var(--color-border)] bg-white" href="/databases" aria-label="Back to databases">
        <ArrowLeft class="size-4" />
      </a>
      <div>
        <h1 class="text-2xl font-semibold tracking-normal">Create Database Branch</h1>
        <p class="mt-1 text-sm text-slate-500">schema-only preview branch を作成するための入力項目です。</p>
      </div>
    </div>

    <div class="grid grid-cols-[1fr_320px] gap-5">
      <form class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-6 shadow-sm">
        <div class="grid grid-cols-2 gap-5">
          <label class="space-y-2 text-sm font-medium">
            <span>Source database</span>
            <UiSelect bind:value={source} options={databaseOptions} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Branch name</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value={`${source}-preview-43`} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Mode</span>
            <UiSelect value="SchemaOnly" options={[{ value: 'SchemaOnly', label: 'SchemaOnly' }]} disabled />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>TTL hours</span>
            <UiSelect bind:value={ttl} options={[{ value: '8', label: '8' }, { value: '24', label: '24' }, { value: '72', label: '72' }]} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Storage</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value="1Gi" />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Owner</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value="app" />
          </label>
        </div>

        <div class="mt-6 flex justify-end gap-3 border-t border-[var(--color-border)] pt-5">
          <Button variant="secondary">Dry run</Button>
          <Button variant="primary">
            <Send class="size-4" />
            Submit Request
          </Button>
        </div>
      </form>

      <aside class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
        <GitBranch class="size-6 text-[var(--color-primary)]" />
        <h2 class="mt-4 font-semibold">Branch behavior</h2>
        <dl class="mt-4 space-y-3 text-sm">
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Source</dt><dd>{source}</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Mode</dt><dd>SchemaOnly</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">TTL</dt><dd>{ttl}h</dd></div>
        </dl>
        <p class="mt-5 border-t border-slate-200 pt-4 text-sm text-slate-500">
          データ行はコピーせず、schema のみを preview database に複製する想定です。
        </p>
      </aside>
    </div>
  </section>
</ConsoleShell>
