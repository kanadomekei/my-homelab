<script lang="ts">
  import { Tabs } from 'bits-ui';
  import type { Snippet } from 'svelte';
  import { cn } from '$lib/utils/cn';

  type TabItem = {
    value: string;
    label: string;
  };

  type TabsProps = {
    value?: string;
    items: TabItem[];
    children: Snippet;
    class?: string;
  };

  let { value = $bindable(), items, children, class: className = '' }: TabsProps = $props();
</script>

<Tabs.Root bind:value class={cn('space-y-4', className)}>
  <Tabs.List class="flex border-b border-[var(--color-border)]">
    {#each items as item}
      <Tabs.Trigger
        value={item.value}
        class="border-b-2 border-transparent px-4 py-3 text-sm font-medium text-slate-600 outline-none transition hover:text-[var(--color-text)] data-[state=active]:border-[var(--color-primary)] data-[state=active]:text-[var(--color-primary)]"
      >
        {item.label}
      </Tabs.Trigger>
    {/each}
  </Tabs.List>
  {@render children()}
</Tabs.Root>
