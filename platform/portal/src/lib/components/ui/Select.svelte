<script lang="ts">
  import { Select } from 'bits-ui';
  import { ChevronDown } from '@lucide/svelte';
  import { cn } from '$lib/utils/cn';

  type SelectOption = {
    value: string;
    label: string;
    disabled?: boolean;
  };

  type SelectProps = {
    value?: string;
    options: SelectOption[];
    class?: string;
    contentClass?: string;
    name?: string;
    disabled?: boolean;
  };

  let {
    value = $bindable(),
    options,
    class: className = '',
    contentClass = '',
    name,
    disabled = false
  }: SelectProps = $props();
</script>

<Select.Root type="single" bind:value {name} {disabled} items={options}>
  <Select.Trigger
    class={cn(
      'flex h-10 items-center justify-between gap-3 rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)] px-3 text-sm shadow-sm outline-none transition hover:bg-slate-50 focus-visible:ring-2 focus-visible:ring-blue-300 disabled:pointer-events-none disabled:opacity-50',
      className
    )}
  >
    <Select.Value />
    <ChevronDown class="size-4 text-slate-500" />
  </Select.Trigger>
  <Select.Portal>
    <Select.Content
      class={cn(
        'z-50 min-w-[var(--bits-select-anchor-width)] rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)] p-1 shadow-lg',
        contentClass
      )}
    >
      {#each options as option}
        <Select.Item
          value={option.value}
          label={option.label}
          disabled={option.disabled}
          class="cursor-pointer rounded px-3 py-2 text-sm outline-none hover:bg-[var(--color-primary-subtle)] data-[highlighted]:bg-[var(--color-primary-subtle)] data-[disabled]:pointer-events-none data-[disabled]:opacity-50"
        >
          {option.label}
        </Select.Item>
      {/each}
    </Select.Content>
  </Select.Portal>
</Select.Root>
