import { defineConfig } from 'vitest/config';
import path from 'path';
import { execSync } from 'child_process';

// Database initialization script path
const DB_INIT_SCRIPT = path.resolve(
  __dirname,
  '../scripts/init-sqlite-db.sh'
);

export default defineConfig({
  test: {
    environment: 'node',
    include: ['src/**/*.test.ts'],
    globals: true,
    // Test files share a single SQLite database, so they must not run concurrently.
    fileParallelism: false,
    // Initialize the SQLite database with all Prisma schema tables before running tests.
    // This ensures the User table and all other required tables exist before setup.ts runs.
    setupFiles: [
      './src/tests/setup.dbinit.ts',
    ],
    testTimeout: 30000,
    env: {
      NODE_ENV: 'test',
      VITEST: 'true',
      JWT_SECRET: 'test-secret-key-for-testing',
      JWT_ACCESS_TOKEN_EXPIRY: '15m',
      JWT_REFRESH_TOKEN_EXPIRY: '7d',
    },
  },
  resolve: {
    alias: {
      '@': path.resolve(__dirname, './src'),
    },
  },
});