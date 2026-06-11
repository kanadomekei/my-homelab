<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import UiSelect from '$lib/components/ui/Select.svelte';
  import { ArrowLeft, Database, Send } from '@lucide/svelte';

  let engine = $state('PostgreSQL');
  let environment = $state('dev');
  let size = $state('small');
</script>

<ConsoleShell active="Databases">
  <section class="max-w-5xl space-y-6">
    <div class="flex items-center gap-3">
      <a class="inline-grid size-9 place-items-center rounded-md border border-[var(--color-border)] bg-white" href="/databases" aria-label="Back to databases">
        <ArrowLeft class="size-4" />
      </a>
      <div>
        <h1 class="text-2xl font-semibold tracking-normal">Create Database</h1>
        <p class="mt-1 text-sm text-slate-500">DatabaseInstance を作成するための入力項目です。</p>
      </div>
    </div>

    <div class="grid grid-cols-[1fr_320px] gap-5">
      <form class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-6 shadow-sm">
        <div class="grid grid-cols-2 gap-5">
          <label class="space-y-2 text-sm font-medium">
            <span>Name</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value="app-main" />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Environment</span>
            <UiSelect bind:value={environment} options={[{ value: 'dev', label: 'dev' }, { value: 'prod', label: 'prod' }]} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Engine</span>
            <UiSelect bind:value={engine} options={[{ value: 'PostgreSQL', label: 'PostgreSQL' }, { value: 'MySQL', label: 'MySQL' }]} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Size</span>
            <UiSelect bind:value={size} options={[{ value: 'small', label: 'small / 1 CPU / 2 GiB' }, { value: 'medium', label: 'medium / 2 CPU / 4 GiB' }]} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Version</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value={engine === 'MySQL' ? '8.4' : '17'} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Storage</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value="10Gi" />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Database name</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value="app" />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Owner username</span>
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
        <Database class="size-6 text-[var(--color-primary)]" />
        <h2 class="mt-4 font-semibold">Request summary</h2>
        <dl class="mt-4 space-y-3 text-sm">
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Environment</dt><dd>{environment}</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Engine</dt><dd>{engine}</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Runtime</dt><dd>{engine === 'MySQL' ? 'mysql-percona' : 'postgres-cloudnativepg'}</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Size</dt><dd>{size}</dd></div>
        </dl>
        <p class="mt-5 border-t border-slate-200 pt-4 text-sm text-slate-500">
          prod では approval が必要になり、dev では self-service で作成される想定です。
        </p>
      </aside>
    </div>
  </section>
</ConsoleShell>
