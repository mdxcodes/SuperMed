import { PrismaClient } from '@prisma/client';

/**
 * Removes corridor/traffic artifacts left behind by repeated manual
 * end-to-end runs, keeping only the seeded demo emergency's corridor.
 *
 * Intended for local development only. Run `npm run db:seed` afterwards to
 * restore the canonical demo dataset.
 */
const prisma = new PrismaClient();

async function main() {
  const seeded = await prisma.emergency.findFirst({
    where: {
      patientId: {
        not: undefined
      },
      notes: 'Seeded demo emergency for traffic clearance workflow'
    },
    select: { id: true }
  });

  const keepId = seeded?.id ?? null;
  console.log('keeping seeded emergency:', keepId);

  const stale = await prisma.emergency.findMany({
    where: keepId ? { id: { not: keepId } } : undefined,
    select: { id: true }
  });

  for (const e of stale) {
    await prisma.assignmentDecision.deleteMany({ where: { emergencyId: e.id } });
    await prisma.corridorEvent.deleteMany({ where: { corridor: { emergencyId: e.id } } });
    await prisma.clearanceTaskEvent.deleteMany({ where: { clearanceTask: { emergencyId: e.id } } });
    await prisma.clearanceTask.deleteMany({ where: { emergencyId: e.id } });
    await prisma.routeSegment.deleteMany({ where: { emergencyId: e.id } });
    await prisma.corridor.deleteMany({ where: { emergencyId: e.id } });
    await prisma.emergencyEvent.deleteMany({ where: { emergencyId: e.id } });
    await prisma.assignment.deleteMany({ where: { emergencyId: e.id } });
    await prisma.emergency.delete({ where: { id: e.id } });
  }

  const profiles = await prisma.trafficPoliceProfile.findMany({ select: { userId: true } });
  console.log('cleared emergency artifacts:', stale.length);
  console.log('traffic officers remaining:', profiles.length);
}

main().finally(() => prisma.$disconnect());
