<script lang="ts">
  import { Dialog } from 'bits-ui';
  import { X } from '@lucide/svelte';
  import type { Snippet } from 'svelte';
  import Button from './Button.svelte';

  type DialogProps = {
    open?: boolean;
    title: string;
    description?: string;
    trigger?: Snippet;
    children: Snippet;
  };

  let { open = $bindable(false), title, description, trigger, children }: DialogProps = $props();
</script>

<Dialog.Root bind:open>
  {#if trigger}
    <Dialog.Trigger>
      {@render trigger()}
    </Dialog.Trigger>
  {/if}
  <Dialog.Portal>
    <Dialog.Overlay class="fixed inset-0 z-40 bg-slate-950/30" />
    <Dialog.Content
      class="fixed left-1/2 top-1/2 z-50 w-[min(560px,calc(100vw-2rem))] -translate-x-1/2 -translate-y-1/2 rounded-[var(--radius-panel)] border border-[var(--color-border)] bg-[var(--color-surface)] p-5 shadow-xl"
    >
      <div class="flex items-start justify-between gap-4">
        <div>
          <Dialog.Title class="text-lg font-semibold">{title}</Dialog.Title>
          {#if description}
            <Dialog.Description class="mt-1 text-sm text-[var(--color-text-muted)]">
              {description}
            </Dialog.Description>
          {/if}
        </div>
        <Dialog.Close>
          <Button variant="ghost" size="icon" aria-label="Close dialog">
            <X class="size-4" />
          </Button>
        </Dialog.Close>
      </div>
      <div class="mt-5">
        {@render children()}
      </div>
    </Dialog.Content>
  </Dialog.Portal>
</Dialog.Root>
