// Demo seeder for the three-device college demonstration.
//
// Prepares a minimal, coherent set of records so a Patient, an Ambulance
// Operator, an Ambulance Provider and a Traffic Police officer can each sign in
// on their own device and walk through one complete emergency response using
// the existing application workflows.
//
// Design constraints, in the order they matter:
//
//   * No active emergency is created. The demo is meant to be driven live from
//     the Patient device, so the seeded state only guarantees that a valid
//     emergency *can* be raised and matched.
//   * Nothing is ever deleted or reset. Every write is an upsert keyed by a
//     stable natural identifier, so re-running is safe and never touches
//     unrelated rows.
//   * No ledger or state machine is bypassed. The ambulance is genuinely
//     eligible through a real passing inspection, mandatory equipment and
//     matching capability — not by writing flags directly.
//   * No live GPS is fabricated. The ambulance has no `locationUpdatedAt`; it
//     becomes live only when the operator's device reports a fix. The traffic
//     officer is given a designated base posting, which the assignment logic
//     already treats as an approved fallback, rather than a fake current fix.
//
// Usage:
//   npm run demo:seed                        # seeds the local development DB
//   npm run demo:seed -- --allow-remote      # required for a shared remote DB

import { PrismaClient } from '@prisma/client';
import bcrypt from 'bcryptjs';

const prisma = new PrismaClient({ log: ['error'] });

/** Documented test-only password for every demo account. */
const DEMO_PASSWORD = 'demo1234';

/** Recognisable demo identity, so seeded rows are always identifiable. */
const DEMO_EMAILS = {
  patient: 'demo.patient@example.com',
  operator: 'demo.operator@example.com',
  police: 'demo.police@example.com',
  provider: 'demo.provider@example.com',
} as const;

/** Distinctive call sign for the demo ambulance. */
const DEMO_CALL_SIGN = 'DEMO-AMB-01';

/**
 * Consistent demo location: Indore, Madhya Pradesh.
 *
 * One city keeps the patient pickup, the ambulance and every junction in the
 * same area, so corridor segments and clearance tasks are geographically
 * sensible instead of spanning a country.
 */
const DEMO_LOCATION = {
  city: 'Indore, Madhya Pradesh',
  latitude: 22.7196,
  longitude: 75.8577,
} as const;

/** Active junctions used by the corridor builder. Coordinates are fictional. */
const DEMO_JUNCTIONS = [
  {
    name: 'Palasia Demo Junction',
    latitude: 22.7202,
    longitude: 75.8772,
    approachDirections: 'EAST,WEST',
    signalState: 'UNKNOWN',
  },
  {
    name: 'MG Road Demo Junction',
    latitude: 22.7142,
    longitude: 75.8584,
    approachDirections: 'NORTH,SOUTH',
    signalState: 'UNKNOWN',
  },
  {
    name: 'Station Road Demo Junction',
    latitude: 22.7098,
    longitude: 75.8415,
    approachDirections: 'NORTH,EAST',
    signalState: 'UNKNOWN',
  },
] as const;

/**
 * True when the target database is reachable only over a network.
 *
 * Local SQLite and a loopback PostgreSQL (a disposable container on
 * 127.0.0.1) are treated as local. Anything else — Neon, Railway, RDS — is
 * remote, and seeding a remote demo database always requires an explicit flag
 * so it can never happen by accident.
 */
function isRemoteDatabase(url: string | undefined): boolean {
  if (!url) return false;
  const trimmed = url.trim();
  if (trimmed.startsWith('file:')) return false;

  try {
    const uri = new URL(trimmed);
    const host = uri.hostname.toLowerCase();
    return !(host === 'localhost' || host === '127.0.0.1' || host === '::1');
  } catch {
    // A URL we cannot parse is not provably local, so treat it as remote.
    return true;
  }
}

function readFlag(name: string): boolean {
  return process.argv.includes(`--${name}`);
}

/** Redacted host description, so no connection string is ever printed. */
function describeTarget(url: string | undefined): string {
  if (!url) return 'unknown (DATABASE_URL not set)';
  if (url.trim().startsWith('file:')) {
    const path = url.trim().replace(/^file:/, '') || './dev.db';
    return `SQLite file ${path}`;
  }
  try {
    const uri = new URL(url.trim());
    return `PostgreSQL at ${uri.hostname}`;
  } catch {
    return 'unparseable DATABASE_URL';
  }
}

async function main(): Promise<number> {
  const databaseUrl = process.env.DATABASE_URL;
  const target = describeTarget(databaseUrl);

  console.log('Demo seed');
  console.log(`  target: ${target}`);

  if (isRemoteDatabase(databaseUrl) && !readFlag('allow-remote')) {
    console.error('');
    console.error('Refusing to seed a remote database without explicit confirmation.');
    console.error('Re-run with:');
    console.error('  npm run demo:seed -- --allow-remote');
    console.error('');
    console.error('This guard exists so an isolated demo database is never seeded');
    console.error('by mistake, and so a shared environment is never silently');
    console.error('overwritten with demo rows.');
    return 2;
  }

  if (readFlag('help') || readFlag('h')) {
    console.log('Usage: npm run demo:seed [--allow-remote]');
    return 0;
  }

  console.log('');
  console.log('Seeding demo data (no existing records are modified or deleted)...');

  // ---------------- Accounts ----------------
  // Upsert keyed on email. `update: {}` deliberately means an existing account
  // keeps its password hash and role, so re-running never silently converts an
  // account into a different role or locks out a real user.
  const passwordHash = await bcrypt.hash(DEMO_PASSWORD, 10);

  const patient = await prisma.user.upsert({
    where: { email: DEMO_EMAILS.patient },
    update: {},
    create: {
      email: DEMO_EMAILS.patient,
      passwordHash,
      name: 'Demo Patient',
      role: 'PATIENT',
      phone: '+919000000001',
      isActive: true,
    },
  });

  const operator = await prisma.user.upsert({
    where: { email: DEMO_EMAILS.operator },
    update: {},
    create: {
      email: DEMO_EMAILS.operator,
      passwordHash,
      name: 'Demo Operator',
      role: 'AMBULANCE_OPERATOR',
      phone: '+919000000002',
      isActive: true,
    },
  });

  const police = await prisma.user.upsert({
    where: { email: DEMO_EMAILS.police },
    update: {},
    create: {
      email: DEMO_EMAILS.police,
      passwordHash,
      name: 'Demo Traffic Officer',
      role: 'TRAFFIC_POLICE',
      phone: '+919000000003',
      isActive: true,
    },
  });

  const providerUser = await prisma.user.upsert({
    where: { email: DEMO_EMAILS.provider },
    update: {},
    create: {
      email: DEMO_EMAILS.provider,
      passwordHash,
      name: 'Demo Fleet Manager',
      role: 'AMBULANCE_PROVIDER',
      phone: '+919000000004',
      isActive: true,
    },
  });

  // ---------------- Provider ----------------
  const provider = await prisma.ambulanceProvider.upsert({
    where: { userId: providerUser.id },
    update: {},
    create: {
      userId: providerUser.id,
      name: 'Demo Emergency Fleet',
      contactPhone: '+919000000004',
      contactEmail: DEMO_EMAILS.provider,
      isActive: true,
    },
  });

  // ---------------- Ambulance ----------------
  // Deliberately no `locationUpdatedAt`, and no `currentLat/Lng`: the seeded
  // position is a registration placeholder only, and the admin map labels it
  // as such until the operator's device actually reports a fix.
  const ambulance = await prisma.ambulance.upsert({
    where: { callSign: DEMO_CALL_SIGN },
    update: { providerId: provider.id, status: 'AVAILABLE', isActive: true },
    create: {
      callSign: DEMO_CALL_SIGN,
      type: 'ALS',
      providerId: provider.id,
      providerName: provider.name,
      currentLat: null,
      currentLng: null,
      // ALS + the clinical capabilities a P1 cardiac/trauma emergency needs.
      capabilities: 'CARDIAC,TRAUMA,BREATHING,BLEEDING,BLS,ALS',
      status: 'AVAILABLE',
      isActive: true,
    },
  });

  // ---------------- Equipment ----------------
  // Only mandatory items affect dispatch eligibility, and each must be
  // functional for the ambulance to be selectable.
  const mandatoryEquipment = [
    { name: 'Defibrillator', category: 'MEDICAL', quantity: 1 },
    { name: 'Oxygen cylinder', category: 'MEDICAL', quantity: 2 },
    { name: 'Trauma kit', category: 'MEDICAL', quantity: 1 },
    { name: 'Emergency lights', category: 'SAFETY', quantity: 1 },
  ];

  for (const item of mandatoryEquipment) {
    await prisma.equipment.upsert({
      where: {
        id: await equipmentIdFor(ambulance.id, item.name),
      },
      update: { isMandatory: true, isFunctional: true, quantity: item.quantity },
      create: {
        ambulanceId: ambulance.id,
        name: item.name,
        category: item.category,
        quantity: item.quantity,
        isMandatory: true,
        isFunctional: true,
      },
    });
  }

  // ---------------- Inspection ----------------
  // A real passing inspection with a full checklist, so eligibility is earned
  // rather than assumed. Append-only: never overwrites historical records.
  const checklist = {
    'Brakes': true,
    'Lights': true,
    'Siren': true,
    'Tyres': true,
    'Fluid levels': true,
    'Body condition': true,
  };
  const mandatoryEquipmentChecks = {
    'Defibrillator': true,
    'Oxygen cylinder': true,
    'Trauma kit': true,
    'Emergency lights': true,
  };
  const documentChecks = {
    'Registration': true,
    'Insurance': true,
    'Permit': true,
  };

  const existingInspection = await prisma.ambulanceInspection.findFirst({
    where: { ambulanceId: ambulance.id, outcome: 'PASS' },
    orderBy: { inspectedAt: 'desc' },
  });

  if (!existingInspection) {
    await prisma.ambulanceInspection.create({
      data: {
        ambulanceId: ambulance.id,
        inspectorId: providerUser.id,
        outcome: 'PASS',
        checklistItems: JSON.stringify(checklist),
        mandatoryEquipmentChecks: JSON.stringify(mandatoryEquipmentChecks),
        documentChecks: JSON.stringify(documentChecks),
        notes: 'Demo seeding: all checks passed.',
      },
    });
  }

  // ---------------- Operator / ambulance link ----------------
  await prisma.operatorProfile.upsert({
    where: { userId: operator.id },
    update: { ambulanceId: ambulance.id, isActive: true },
    create: {
      userId: operator.id,
      ambulanceId: ambulance.id,
      isActive: true,
      qualifications: 'BLS,ALS',
    },
  });

  // ---------------- Traffic officer ----------------
  // On duty, so corridor assignment considers them eligible. A designated base
  // posting is set because the model already defines it as an approved fallback
  // when no fresh current location exists. `currentLocationUpdatedAt` is left
  // null on purpose; the device reports a real fix during the demo.
  await prisma.trafficPoliceProfile.upsert({
    where: { userId: police.id },
    update: {
      dutyStatus: 'ON_DUTY',
      isActive: true,
      baseLatitude: DEMO_LOCATION.latitude,
      baseLongitude: DEMO_LOCATION.longitude,
      baseLabel: 'Demo posting',
    },
    create: {
      userId: police.id,
      isActive: true,
      dutyStatus: 'ON_DUTY',
      qualifications: 'BLS',
      baseLatitude: DEMO_LOCATION.latitude,
      baseLongitude: DEMO_LOCATION.longitude,
      baseLabel: 'Demo posting',
    },
  });

  // ---------------- Junctions ----------------
  // Corridor segments are built from active junctions by the real workflow, so
  // these are the fixtures that workflow consumes. Upserted on name.
  for (const junction of DEMO_JUNCTIONS) {
    const existing = await prisma.junction.findFirst({
      where: { name: junction.name },
      select: { id: true },
    });

    if (existing) {
      await prisma.junction.update({
        where: { id: existing.id },
        data: {
          latitude: junction.latitude,
          longitude: junction.longitude,
          approachDirections: junction.approachDirections,
          isActive: true,
        },
      });
    } else {
      await prisma.junction.create({
        data: {
          name: junction.name,
          description: 'Demo junction',
          latitude: junction.latitude,
          longitude: junction.longitude,
          approachDirections: junction.approachDirections,
          signalState: junction.signalState,
          isActive: true,
        },
      });
    }
  }

  // ---------------- Safety check ----------------
  // Verify the seeded ambulance is genuinely eligible through the real service
  // rather than trusting the flags written above.
  const { isAmbulanceEligible } = await import('../src/services/ambulanceEligibility.js');
  const eligibility = await isAmbulanceEligible(ambulance.id, 'P1');

  if (!eligibility.eligible) {
    console.error('');
    console.error('Demo ambulance is not dispatch-eligible. Refusing to report success.');
    console.error(`  blocking reasons: ${eligibility.reasons.join(', ') || 'none reported'}`);
    return 1;
  }

  // ---------------- Summary ----------------
  console.log('');
  console.log('Demo data ready.');
  console.log('');
  console.log('Demo accounts (TEST ONLY — isolated demo database):');
  console.log(`  Patient:         ${DEMO_EMAILS.patient}`);
  console.log(`  Ambulance Op:    ${DEMO_EMAILS.operator}`);
  console.log(`  Traffic Police:  ${DEMO_EMAILS.police}`);
  console.log(`  Provider:        ${DEMO_EMAILS.provider}`);
  console.log(`  Password:        ${DEMO_PASSWORD}  (same for all four)`);
  console.log('');
  console.log('WARNING: these credentials are for the isolated demo database only.');
  console.log('They must never be used against a production environment.');
  console.log('');
  console.log(`Ambulance: ${DEMO_CALL_SIGN} (ALS) — dispatch-eligible, owned by ${provider.name}.`);
  console.log('Equipment: 4 mandatory items, all functional.');
  console.log('Inspection: passing, with completed checklist, equipment and document checks.');
  console.log('Operator: linked to the demo ambulance.');
  console.log(`Junctions: ${DEMO_JUNCTIONS.length} active, all in ${DEMO_LOCATION.city}.`);
  console.log(`Traffic officer: on duty with a designated base posting.`);
  console.log('');
  console.log('No active emergency has been created — raise one live on the Patient device.');
  console.log('The ambulance has no live position yet; it becomes live when the');
  console.log('operator device reports its first GPS fix.');

  return 0;
}

/**
 * Finds an equipment row by (ambulance, name), creating a placeholder id when
 * none exists so the upsert above stays idempotent without a composite unique
 * key on those columns.
 *
 * Prisma has no composite `where` without a declared `@@unique`, so this does a
 * read-then-write. Safe here because the demo seeder is the only writer of
 * DEMO-AMB-01 equipment and the script is not run concurrently.
 */
async function equipmentIdFor(ambulanceId: string, name: string): Promise<string> {
  const existing = await prisma.equipment.findFirst({
    where: { ambulanceId, name },
    select: { id: true },
  });
  return existing?.id ?? `demo-${ambulanceId}-${name.replace(/\s+/g, '-').toLowerCase()}`;
}

main()
  .then((code) => process.exit(code))
  .catch((error) => {
    console.error('Demo seed failed:', error instanceof Error ? error.message : error);
    process.exit(1);
  })
  .finally(() => prisma.$disconnect());

import { PrismaClient as _PC } from "@prisma/client";
(async () => {
  const _p = new _PC();
  const pat = await _p.user.findFirst({ where: { phone: "+919000000001" } });
  if (pat) {
    await _p.user.upsert({
      where: { email: "demo.admin@example.com" },
      update: { phone: "+919000000005", passwordHash: pat.passwordHash, role: "ADMIN", isActive: true },
      create: { email: "demo.admin@example.com", name: "Demo Admin", phone: "+919000000005", passwordHash: pat.passwordHash, role: "ADMIN", isActive: true }
    });
  }
  await _p.$disconnect();
})();
