<script lang="ts">
  import {
    Activity,
    Bell,
    Cloud,
    Database,
    Home,
    Menu,
    Monitor,
    Search,
    Settings,
    Shapes,
    UserRoundCheck
  } from '@lucide/svelte';
  import type { Snippet } from 'svelte';
  import { projects } from '$lib/mock/resources';
  import Button from '$lib/components/ui/Button.svelte';
  import UiSelect from '$lib/components/ui/Select.svelte';

  type ConsoleShellProps = {
    active: string;
    children: Snippet;
  };

  let { active, children }: ConsoleShellProps = $props();
  let selectedProject = $state(projects[0].id);
  let selectedEnv = $state('dev');
  const projectOptions = projects.map((project) => ({ value: project.id, label: project.name }));
  const environmentOptions = ['dev', 'preview', 'prod'].map((env) => ({ value: env, label: env }));

  const navItems = [
    { label: 'Overview', href: '/', icon: Home },
    { label: 'Compute', href: '/compute', icon: Monitor },
    { label: 'Databases', href: '/databases', icon: Database },
    { label: 'Applications', href: '/applications', icon: Shapes },
    { label: 'Approvals', href: '/approvals', icon: UserRoundCheck },
    { label: 'Activity', href: '/activity', icon: Activity },
    { label: 'Settings', href: '/settings', icon: Settings }
  ];
</script>

<div class="min-h-screen bg-[var(--color-bg)] text-[var(--color-text)]">
  <header
    class="sticky top-0 z-20 flex h-16 items-center gap-3 border-b border-[var(--color-border)] bg-[var(--color-surface)] px-5"
  >
    <Button variant="ghost" size="icon" aria-label="Open navigation">
      <Menu class="size-5" />
    </Button>
    <div class="flex items-center gap-2 font-semibold">
      <Cloud class="size-6 text-[var(--color-primary)]" />
      <span>Home Cloud</span>
    </div>

    <UiSelect class="ml-4 min-w-52" bind:value={selectedProject} options={projectOptions} />
    <UiSelect class="min-w-24" bind:value={selectedEnv} options={environmentOptions} />

    <div
      class="ml-auto hidden h-10 w-[420px] items-center gap-2 rounded-[var(--radius-control)] border border-[var(--color-border)] bg-[var(--color-surface)] px-3 text-sm text-[var(--color-text-muted)] shadow-sm lg:flex"
    >
      <Search class="size-4" />
      <span>リソース、ドキュメント、コマンドを検索...</span>
      <kbd class="ml-auto text-xs text-slate-400">⌘K</kbd>
    </div>
    <Button variant="secondary" size="icon" aria-label="Notifications">
      <Bell class="size-4" />
    </Button>
    <div class="grid size-9 place-items-center rounded-full bg-slate-700 text-sm font-semibold text-white">KK</div>
  </header>

  <div class="grid grid-cols-[220px_1fr]">
    <aside
      class="min-h-[calc(100vh-4rem)] border-r border-[var(--color-border)] bg-[var(--color-surface)] p-4"
    >
      <nav class="space-y-1">
        {#each navItems as item}
          {@const Icon = item.icon}
          <a
            href={item.href}
            class={[
              'flex items-center gap-3 rounded-md px-3 py-2 text-sm',
              active === item.label
                ? 'bg-[var(--color-primary-subtle)] font-semibold text-[var(--color-primary)]'
                : 'text-slate-700 hover:bg-slate-50'
            ]}
          >
            <Icon class="size-4" />
            {item.label}
          </a>
        {/each}
      </nav>
    </aside>

    <main class="p-7">
      {@render children()}
    </main>
  </div>
</div>
