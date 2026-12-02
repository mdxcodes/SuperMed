import { execSync } from 'child_process';
import { beforeAll, afterAll } from 'vitest';

export { beforeAll, afterAll };

const DB_INIT_SCRIPT = '/secondary/Ambulance_Emergency Responder/clean-project/scripts/init-sqlite-db.sh';

beforeAll(() => {
  // Run the SQLite database initialization script to create all Prisma schema tables
  // This ensures all 35+ tables exist before setup.ts attempts prisma.user.upsert()
  try {
    execSync(`bash "${DB_INIT_SCRIPT}"`, {
      stdio: 'inherit',
    });
    console.log('✅ Database initialized successfully - all Prisma schema tables created');
  } catch (error) {
    console.error('❌ Database initialization failed:', error);
    process.exit(1);
  }
});

afterAll(() => {
  // No cleanup needed - database file persists but tables are idempotent
  // The init-sqlite-db.sh uses CREATE TABLE IF NOT EXISTS, so re-running is safe
});