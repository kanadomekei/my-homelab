<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import StatusBadge from '$lib/components/ui/StatusBadge.svelte';
  import Tabs from '$lib/components/ui/Tabs.svelte';
  import { statusTone } from '$lib/utils/status';
  import { Copy, Eye, GitBranch, MoreVertical, Plus } from '@lucide/svelte';
  import { Tabs as BitsTabs } from 'bits-ui';
  import type { PageData } from './$types';

  let { data }: { data: PageData } = $props();
  let tab = $state('overview');

  const tabItems = [
    { value: 'overview', label: 'Overview' },
    { value: 'connection', label: 'Connection' },
    { value: 'branches', label: 'Branches' },
    { value: 'activity', label: 'Activity' },
    { value: 'settings', label: 'Settings' },
  ];
</script>

<ConsoleShell active="Databases">
  <section class="space-y-6">
    <div class="flex items-start justify-between">
      <div>
        <div class="text-sm text-slate-500">
          <a class="text-blue-700" href="/databases">Databases</a>
          <span class="mx-2">/</span>
          {data.database.name}
        </div>
        <div class="mt-3 flex items-center gap-3">
          <h1 class="text-2xl font-semibold tracking-normal">{data.database.name}</h1>
          <StatusBadge tone={statusTone(data.database.status)} label={data.database.status} />
        </div>
        <p class="mt-1 text-sm text-slate-500">
          {data.database.engine} {data.database.version} ・ {data.database.environment} ・ 作成日: {data.database.createdAt}
        </p>
      </div>
      <div class="flex gap-3">
        <Button variant="secondary">
          <MoreVertical class="size-4" />
          Actions
        </Button>
        <a
          class="inline-flex h-10 items-center justify-center gap-2 rounded-[var(--radius-control)] border border-transparent bg-[var(--color-primary)] px-4 text-sm font-medium text-white shadow-sm hover:bg-[var(--color-primary-hover)]"
          href="/databases/branches/new"
        >
          <Plus class="size-4" />
          Create Branch
        </a>
      </div>
    </div>

    <Tabs bind:value={tab} items={tabItems}>
      <BitsTabs.Content value="overview">
        <div class="grid grid-cols-4 gap-4">
          <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
            <div class="text-sm text-slate-500">Engine</div>
            <div class="mt-2 text-xl font-semibold">{data.database.engine}</div>
          </div>
          <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
            <div class="text-sm text-slate-500">Runtime</div>
            <div class="mt-2 text-xl font-semibold">{data.database.runtime}</div>
          </div>
          <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
            <div class="text-sm text-slate-500">Storage</div>
            <div class="mt-2 text-xl font-semibold">{data.database.storageGiB} GiB</div>
          </div>
          <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
            <div class="text-sm text-slate-500">Branches</div>
            <div class="mt-2 text-xl font-semibold">{data.database.branchCount}</div>
          </div>
        </div>
      </BitsTabs.Content>

      <BitsTabs.Content value="connection">
        <div class="grid grid-cols-[1fr_320px] gap-5">
          <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
            <h2 class="font-semibold">接続情報</h2>
            {#if data.secret.data}
              <dl class="mt-5 grid grid-cols-[160px_1fr_auto] items-center gap-x-4 gap-y-4 text-sm">
                <dt class="text-slate-500">Host</dt>
                <dd class="font-mono text-xs">{data.secret.data.fields.host}</dd>
                <dd><Button variant="ghost" size="icon" aria-label="Copy host"><Copy class="size-4" /></Button></dd>
                <dt class="text-slate-500">Port</dt>
                <dd>{data.secret.data.fields.port}</dd>
                <dd><Button variant="ghost" size="icon" aria-label="Copy port"><Copy class="size-4" /></Button></dd>
                <dt class="text-slate-500">Database</dt>
                <dd>{data.secret.data.fields.database}</dd>
                <dd><Button variant="ghost" size="icon" aria-label="Copy database"><Copy class="size-4" /></Button></dd>
                <dt class="text-slate-500">Username</dt>
                <dd>{data.secret.data.fields.username}</dd>
                <dd><Button variant="ghost" size="icon" aria-label="Copy username"><Copy class="size-4" /></Button></dd>
                <dt class="text-slate-500">Password</dt>
                <dd>{data.secret.data.fields.passwordMasked}</dd>
                <dd class="flex gap-1">
                  <Button variant="ghost" size="icon" aria-label="Reveal password"><Eye class="size-4" /></Button>
                  <Button variant="ghost" size="icon" aria-label="Copy password"><Copy class="size-4" /></Button>
                </dd>
                <dt class="text-slate-500">URI</dt>
                <dd class="break-all font-mono text-xs">{data.secret.data.fields.uriMasked}</dd>
                <dd><Button variant="ghost" size="icon" aria-label="Copy uri"><Copy class="size-4" /></Button></dd>
              </dl>
            {:else}
              <p class="mt-4 text-sm text-slate-500">接続 Secret がまだありません。</p>
            {/if}
          </div>

          <aside class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
            <h2 class="font-semibold">Secret policy</h2>
            <dl class="mt-4 space-y-3 text-sm">
              <div class="flex justify-between gap-4"><dt class="text-slate-500">Secret</dt><dd>{data.database.connectionSecretName}</dd></div>
              <div class="flex justify-between gap-4"><dt class="text-slate-500">Reveal</dt><dd>{data.secret.data?.requiresConfirmation ? 'confirm required' : 'allowed'}</dd></div>
              <div class="flex justify-between gap-4"><dt class="text-slate-500">Audit</dt><dd>logged</dd></div>
            </dl>
          </aside>
        </div>
      </BitsTabs.Content>

      <BitsTabs.Content value="branches">
        <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
          <table class="w-full text-left text-sm">
            <thead class="bg-slate-50 text-xs text-slate-500">
              <tr>
                <th class="px-5 py-4 font-medium">Name</th>
                <th class="px-5 py-4 font-medium">Mode</th>
                <th class="px-5 py-4 font-medium">TTL</th>
                <th class="px-5 py-4 font-medium">Status</th>
                <th class="px-5 py-4 font-medium">Created</th>
              </tr>
            </thead>
            <tbody>
              {#each data.branches.data as branch}
                <tr class="border-t border-slate-100">
                  <td class="px-5 py-4 font-semibold text-blue-700">
                    <span class="inline-flex items-center gap-2"><GitBranch class="size-4" />{branch.name}</span>
                  </td>
                  <td class="px-5 py-4">{branch.mode}</td>
                  <td class="px-5 py-4">{branch.ttlHours}h</td>
                  <td class="px-5 py-4"><StatusBadge tone={statusTone(branch.status)} label={branch.status} /></td>
                  <td class="px-5 py-4">{branch.createdAt}</td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
      </BitsTabs.Content>

      <BitsTabs.Content value="activity">
        <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] shadow-sm">
          <table class="w-full text-left text-sm">
            <thead class="bg-slate-50 text-xs text-slate-500">
              <tr>
                <th class="px-5 py-4 font-medium">Time</th>
                <th class="px-5 py-4 font-medium">Actor</th>
                <th class="px-5 py-4 font-medium">Action</th>
                <th class="px-5 py-4 font-medium">Resource</th>
                <th class="px-5 py-4 font-medium">Result</th>
              </tr>
            </thead>
            <tbody>
              {#each data.activities.data.filter((activity) => activity.resource.includes(data.database.name)) as activity}
                <tr class="border-t border-slate-100">
                  <td class="px-5 py-4">{activity.time}</td>
                  <td class="px-5 py-4">{activity.actor}</td>
                  <td class="px-5 py-4">{activity.action}</td>
                  <td class="px-5 py-4">{activity.resource}</td>
                  <td class="px-5 py-4"><StatusBadge tone={activity.result === 'failed' ? 'danger' : 'success'} label={activity.result} /></td>
                </tr>
              {/each}
            </tbody>
          </table>
        </div>
      </BitsTabs.Content>

      <BitsTabs.Content value="settings">
        <div class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-sm">
          <h2 class="font-semibold">Danger zone</h2>
          <div class="mt-4 flex items-center justify-between rounded-md border border-red-200 p-4">
            <div>
              <div class="font-medium">Delete database</div>
              <div class="mt-1 text-sm text-slate-500">prod では approval が必要です。</div>
            </div>
            <Button variant="danger">Request delete</Button>
          </div>
        </div>
      </BitsTabs.Content>
    </Tabs>
  </section>
</ConsoleShell>
