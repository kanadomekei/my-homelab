<script lang="ts">
  import type { Snippet } from 'svelte';
  import type { HTMLButtonAttributes } from 'svelte/elements';
  import { cn } from '$lib/utils/cn';

  type ButtonVariant = 'primary' | 'secondary' | 'ghost' | 'danger';
  type ButtonSize = 'sm' | 'md' | 'icon';

  type ButtonProps = HTMLButtonAttributes & {
    variant?: ButtonVariant;
    size?: ButtonSize;
    children?: Snippet;
  };

  let {
    variant = 'secondary',
    size = 'md',
    class: className = '',
    children,
    type = 'button',
    ...rest
  }: ButtonProps = $props();

  const variantClass: Record<ButtonVariant, string> = {
    primary: 'border-transparent bg-[var(--color-primary)] text-white hover:bg-[var(--color-primary-hover)]',
    secondary: 'border-[var(--color-border)] bg-[var(--color-surface)] text-[var(--color-text)] hover:bg-slate-50',
    ghost: 'border-transparent bg-transparent text-[var(--color-text)] hover:bg-slate-100',
    danger: 'border-red-200 bg-white text-[var(--color-danger)] hover:bg-[var(--color-danger-subtle)]'
  };

  const sizeClass: Record<ButtonSize, string> = {
    sm: 'h-8 px-3 text-xs',
    md: 'h-10 px-4 text-sm',
    icon: 'size-9 p-0'
  };
</script>

<button
  {type}
  class={cn(
    'inline-flex shrink-0 items-center justify-center gap-2 rounded-[var(--radius-control)] border font-medium shadow-sm outline-none transition focus-visible:ring-2 focus-visible:ring-blue-300 disabled:pointer-events-none disabled:opacity-50',
    variantClass[variant],
    sizeClass[size],
    className
  )}
  {...rest}
>
  {@render children?.()}
</button>
