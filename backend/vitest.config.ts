import { defineConfig } from 'vitest/config';
import { WORKERS } from './tests/testDatabase.js';

export default defineConfig({
  test: {
    include: ['tests/**/*.test.ts'],
    globalSetup: './tests/globalSetup.ts',
    maxWorkers: WORKERS,
    testTimeout: 15_000,
  },
});
