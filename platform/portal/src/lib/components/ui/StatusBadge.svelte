<script lang="ts">
  import { cn } from '$lib/utils/cn';

  type StatusTone = 'success' | 'warning' | 'danger' | 'neutral';

  type StatusBadgeProps = {
    tone?: StatusTone;
    label: string;
    class?: string;
  };

  let { tone = 'neutral', label, class: className = '' }: StatusBadgeProps = $props();

  const toneClass: Record<StatusTone, string> = {
    success: 'bg-[var(--color-success-subtle)] text-[var(--color-success)]',
    warning: 'bg-[var(--color-warning-subtle)] text-[var(--color-warning)]',
    danger: 'bg-[var(--color-danger-subtle)] text-[var(--color-danger)]',
    neutral: 'bg-slate-100 text-slate-700'
  };
</script>

<span class={cn('inline-flex rounded-full px-2 py-1 text-xs font-medium', toneClass[tone], className)}>
  {label}
</span>
