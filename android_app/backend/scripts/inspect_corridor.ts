import { PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

const emergencyId = process.argv[2];

async function main() {
  const corridors = await prisma.corridor.findMany({
    where: emergencyId ? { emergencyId } : undefined,
    orderBy: { createdAt: 'asc' },
    include: {
      emergency: { select: { status: true } },
      routeSegments: {
        orderBy: { sequenceNumber: 'asc' },
        include: {
          junction: { select: { name: true } },
          assignedOfficer: { select: { name: true } },
          clearanceTasks: { select: { id: true, taskStatus: true, assignmentMethod: true, assignedOfficerId: true } }
        }
      }
    }
  });

  console.log(`corridors=${corridors.length}`);
  for (const c of corridors) {
    console.log(`corridor ${c.id.slice(0, 8)} status=${c.corridorStatus} phase=${c.currentRoutePhase} emergencyStatus=${c.emergency.status} completedAt=${c.completedAt ? 'set' : 'null'}`);
    for (const s of c.routeSegments) {
      const task = s.clearanceTasks[0];
      console.log(
        `  [${s.routePhase}] seq${s.sequenceNumber} ${s.junction?.name ?? '-'} clearance=${s.clearanceState}` +
        ` segmentOfficer=${s.assignedOfficer ? s.assignedOfficer.name.split(' ')[1] : 'UNASSIGNED'}` +
        ` segMethod=${s.assignmentMethod}` +
        ` task=${task ? `${task.taskStatus}/${task.assignmentMethod}/${task.assignedOfficerId ? 'officer' : 'none'}` : 'NONE'}`
      );
    }
  }

  if (!emergencyId) {
    const un = await prisma.clearanceTask.findMany({
      where: { assignedOfficerId: null },
      include: { routeSegment: { include: { junction: { select: { name: true } } } } }
    });
    console.log(`\nunassigned tasks (all emergencies): ${un.length}`);
    for (const t of un.slice(0, 12)) {
      console.log(`  ${t.id.slice(0, 8)} @ ${t.routeSegment?.junction?.name ?? '-'} status=${t.taskStatus} method=${t.assignmentMethod}`);
    }
  }

  const decisions = await prisma.assignmentDecision.findMany({
    where: emergencyId ? { emergencyId } : undefined,
    orderBy: { decidedAt: 'asc' }
  });
  console.log(`assignmentDecisions=${decisions.length}`);
  for (const d of decisions) {
    console.log(
      `  method=${d.assignmentMethod} dist=${d.distanceMetres ? Math.round(d.distanceMetres) : 'n/a'}m` +
      ` src=${d.locationSourceUsed ?? '-'} wl=${d.officerWorkloadAtSelection ?? '-'}` +
      ` eligible=${d.eligibleCandidateCount} reason=${d.noCandidateReason ?? '-'}`
    );
  }
}

main().finally(() => prisma.$disconnect());
