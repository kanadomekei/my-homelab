import { sveltekit } from '@sveltejs/kit/vite';
import tailwindcss from '@tailwindcss/vite';
import { defineConfig } from 'vite-plus';

export default defineConfig({
  plugins: [tailwindcss(), sveltekit()],
  test: {
    include: ['src/**/*.test.ts'],
  },
  lint: {
    ignorePatterns: ['node_modules/**', '.svelte-kit/**', 'build/**'],
  },
  fmt: {
    ignorePatterns: ['node_modules/**', '.svelte-kit/**', 'build/**'],
    semi: true,
    singleQuote: true,
  },
  run: {
    tasks: {
      check: {
        command: 'svelte-kit sync && svelte-check --tsconfig ./tsconfig.json && vp check',
        cache: true,
      },
      build: {
        command: 'vp build',
        cache: true,
      },
    },
  },
});
