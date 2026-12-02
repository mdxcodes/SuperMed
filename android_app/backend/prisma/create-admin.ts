// One-time first-administrator bootstrap.
//
// There is deliberately NO public endpoint for creating an administrator: this
// script is the only path, and it must be run by someone with shell access to
// the environment. It is never invoked automatically at startup (nothing in
// src/index.ts or package.json's `start`/`build` touches it), so a deploy can
// never silently mint an admin.
//
// Safety properties:
//   * Idempotent in the safe direction — it REFUSES if the email already
//     exists and exits non-zero, rather than updating or deleting anything.
//   * Never prints the password, the hash, a JWT, or the DB connection string.
//   * Only creates ADMIN accounts; it will not lower or raise an existing
//     account's role.
//   * Requires an explicit `--yes` when the target database is anything other
//     than a local SQLite file, so it cannot run against production by
//     accident from a stray `npm run`.
//
// Usage:
//   ADMIN_EMAIL=ops@example.com ADMIN_PASSWORD='...' npx tsx prisma/create-admin.ts --yes
//
// On Railway, run it as a one-off in the service environment so it picks up the
// production DATABASE_URL:
//   railway run -- npx tsx prisma/create-admin.ts --yes

import { prisma } from '../src/lib/prisma.js';
import bcrypt from 'bcryptjs';

const MIN_PASSWORD_LENGTH = 6;
// Matches the pragmatic check the API validators use.
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function readArg(name: string): string | undefined {
  const index = process.argv.indexOf(`--${name}`);
  if (index === -1) return undefined;
  return process.argv[index + 1];
}

function isLocalSqlite(url: string | undefined): boolean {
  if (!url) return false;
  return url.startsWith('file:./') || url.startsWith('file:/');
}

async function main(): Promise<number> {
  const email = process.env.ADMIN_EMAIL?.trim();
  const password = process.env.ADMIN_PASSWORD;
  const name = (process.env.ADMIN_NAME?.trim() || 'Administrator').slice(0, 100);
  const phone = process.env.ADMIN_PHONE?.trim();

  const yes = process.argv.includes('--yes');
  const targetDb = process.env.DATABASE_URL;
  const localTarget = isLocalSqlite(targetDb);

  // Guard: an accidental run against a shared database is refused unless the
  // operator says yes explicitly. This is the only confirmation gate.
  if (!localTarget && !yes) {
    console.error(
      'Refusing to run: the target database is not a local SQLite file.\n' +
        'If you really intend to create an administrator in this database, ' +
        're-run with --yes.'
    );
    return 2;
  }

  if (!email || !password) {
    console.error(
      'Usage: ADMIN_EMAIL=<email> ADMIN_PASSWORD=<password> ' +
        'npx tsx prisma/create-admin.ts' + (localTarget ? '' : ' --yes')
    );
    return 2;
  }

  if (!EMAIL_PATTERN.test(email)) {
    console.error('Refusing to run: ADMIN_EMAIL is not a valid email address.');
    return 2;
  }

  if (password.length < MIN_PASSWORD_LENGTH) {
    console.error(
      `Refusing to run: ADMIN_PASSWORD must be at least ${MIN_PASSWORD_LENGTH} characters.`
    );
    return 2;
  }

  // Idempotency: refuse, never overwrite. An existing account keeps its hash
  // and role exactly as it is.
  const existing = await prisma.user.findUnique({
    where: { email },
    select: { id: true, role: true, isActive: true },
  });

  if (existing) {
    console.error(
      `Refusing to run: an account already exists for ${email}.\n` +
        `  existing role: ${existing.role}\n` +
        `  existing active: ${existing.isActive}\n` +
        'No changes were made. Existing users are never modified by this script.'
    );
    return 1;
  }

  const passwordHash = await bcrypt.hash(password, 10);

  const created = await prisma.user.create({
    data: { email, passwordHash, name, phone, role: 'ADMIN', isActive: true },
    select: { id: true, email: true, name: true, role: true, isActive: true, createdAt: true },
  });

  // Only non-sensitive identifiers are printed. The password and its hash are
  // never written anywhere.
  console.log('Administrator created:');
  console.log(`  id:    ${created.id}`);
  console.log(`  email: ${created.email}`);
  console.log(`  name:  ${created.name}`);
  console.log(`  role:  ${created.role}`);
  console.log(`  active:${created.isActive}`);
  console.log(`  at:    ${created.createdAt.toISOString()}`);
  console.log('');
  console.log('Sign in with that email and the password you supplied.');

  return 0;
}

main()
  .then((code) => process.exit(code))
  .catch((error) => {
    console.error('Bootstrap failed:', error instanceof Error ? error.message : error);
    process.exit(1);
  })
  .finally(() => prisma.$disconnect());
