<script lang="ts">
  import ConsoleShell from '$lib/components/ConsoleShell.svelte';
  import Button from '$lib/components/ui/Button.svelte';
  import UiSelect from '$lib/components/ui/Select.svelte';
  import { ArrowLeft, Monitor, Send } from '@lucide/svelte';

  let image = $state('debian-12');
  let size = $state('small');
  let power = $state('Running');
</script>

<ConsoleShell active="Compute">
  <section class="max-w-5xl space-y-6">
    <div class="flex items-center gap-3">
      <a class="inline-grid size-9 place-items-center rounded-md border border-[var(--color-border)] bg-white" href="/compute" aria-label="Back to compute">
        <ArrowLeft class="size-4" />
      </a>
      <div>
        <h1 class="text-2xl font-semibold tracking-normal">Create VM</h1>
        <p class="mt-1 text-sm text-slate-500">ComputeInstance を作成するための入力項目です。</p>
      </div>
    </div>

    <div class="grid grid-cols-[1fr_320px] gap-5">
      <form class="rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-6 shadow-sm">
        <div class="grid grid-cols-2 gap-5">
          <label class="space-y-2 text-sm font-medium">
            <span>Name</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value="debian-12-lan" />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Image</span>
            <UiSelect bind:value={image} options={[{ value: 'debian-12', label: 'Debian 12' }, { value: 'ubuntu-24-04', label: 'Ubuntu 24.04' }, { value: 'nixos-26-05', label: 'NixOS 26.05' }]} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Size</span>
            <UiSelect bind:value={size} options={[{ value: 'small', label: 'small / 2 vCPU / 4 GiB' }, { value: 'medium', label: 'medium / 4 vCPU / 8 GiB' }]} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>Initial power</span>
            <UiSelect bind:value={power} options={[{ value: 'Running', label: 'Running' }, { value: 'Stopped', label: 'Stopped' }]} />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>SSH public key Secret</span>
            <input class="h-10 w-full rounded-[var(--radius-control)] border border-[var(--color-border)] px-3 text-sm" value="kanadome-ssh-key" />
          </label>
          <label class="space-y-2 text-sm font-medium">
            <span>LAN access</span>
            <UiSelect value="auto" options={[{ value: 'auto', label: 'Auto assign LAN IP' }]} disabled />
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
        <Monitor class="size-6 text-[var(--color-primary)]" />
        <h2 class="mt-4 font-semibold">VM summary</h2>
        <dl class="mt-4 space-y-3 text-sm">
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Image</dt><dd>{image}</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Size</dt><dd>{size}</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Power</dt><dd>{power}</dd></div>
          <div class="flex justify-between gap-4"><dt class="text-slate-500">Network</dt><dd>LAN IP auto</dd></div>
        </dl>
        <p class="mt-5 border-t border-slate-200 pt-4 text-sm text-slate-500">
          SSH key は Kubernetes Secret 参照で注入し、LAN IP は Cilium LB IPAM 側で割り当てる想定です。
        </p>
      </aside>
    </div>
  </section>
</ConsoleShell>
