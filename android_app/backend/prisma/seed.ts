import { PrismaClient } from '@prisma/client';
import bcrypt from 'bcryptjs';

const prisma = new PrismaClient();

// Idempotent seeding: uses upserts so the script can be run repeatedly.

async function main() {
  console.log('Seeding database...');

  // Hash password for all test users (all demo accounts use password demo1234)
  const passwordHash = await bcrypt.hash('demo1234', 10);

  // Create test users (idempotent)
  const patient = await prisma.user.upsert({
    where: { email: 'patient@test.com' },
    update: {},
    create: {
      email: 'patient@test.com',
      passwordHash,
      name: 'Test Patient',
      role: 'PATIENT',
      phone: '+919876543210',
      isActive: true
    }
  });

  const operator = await prisma.user.upsert({
    where: { email: 'operator@test.com' },
    update: {},
    create: {
      email: 'operator@test.com',
      passwordHash,
      name: 'Test Operator',
      role: 'AMBULANCE_OPERATOR',
      phone: '+919876543211',
      isActive: true
    }
  });

  const admin = await prisma.user.upsert({
    where: { email: 'admin@test.com' },
    update: {},
    create: {
      email: 'admin@test.com',
      passwordHash,
      name: 'Test Admin',
      role: 'ADMIN',
      phone: '+919876543212',
      isActive: true
    }
  });

  const officer1 = await prisma.user.upsert({
    where: { email: 'traffic1@test.com' },
    update: {},
    create: {
      email: 'traffic1@test.com',
      passwordHash,
      name: 'Officer Priya Sharma',
      role: 'TRAFFIC_POLICE',
      phone: '+919876543213',
      isActive: true
    }
  });

  const officer2 = await prisma.user.upsert({
    where: { email: 'traffic2@test.com' },
    update: {},
    create: {
      email: 'traffic2@test.com',
      passwordHash,
      name: 'Officer Rahul Verma',
      role: 'TRAFFIC_POLICE',
      phone: '+919876543214',
      isActive: true
    }
  });

  // Ambulance provider: owns the seeded ambulance and manages its fleet.
  // Has no platform-wide privileges — its access is limited to its own fleet.
  const providerUser = await prisma.user.upsert({
    where: { email: 'provider@test.com' },
    update: {},
    create: {
      email: 'provider@test.com',
      passwordHash,
      name: 'City Emergency Services',
      role: 'AMBULANCE_PROVIDER',
      phone: '+919876543215',
      isActive: true
    }
  });

  console.log('Users ready:', {
    patient: patient.id,
    operator: operator.id,
    admin: admin.id,
    officer1: officer1.id,
    officer2: officer2.id,
    provider: providerUser.id
  });

  // Create traffic police profiles (idempotent)
  // Deterministic fictional coordinates spread around Indore junctions.
  await prisma.trafficPoliceProfile.upsert({
    where: { userId: officer1.id },
    update: {
      dutyStatus: 'ON_DUTY',
      dutyStatusUpdatedAt: new Date(),
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationAccuracyM: 12,
      currentLocationUpdatedAt: new Date(),
      baseLatitude: 22.7196,
      baseLongitude: 75.8577,
      baseLabel: 'North Zone Station (Indore)'
    },
    create: {
      userId: officer1.id,
      badgeNumber: 'TP-1001',
      department: 'City Traffic Control - North Zone',
      isActive: true,
      dutyStatus: 'ON_DUTY',
      dutyStatusUpdatedAt: new Date(),
      currentLatitude: 22.7196,
      currentLongitude: 75.8577,
      currentLocationAccuracyM: 12,
      currentLocationUpdatedAt: new Date(),
      baseLatitude: 22.7196,
      baseLongitude: 75.8577,
      baseLabel: 'North Zone Station (Indore)',
      qualifications: 'TRAFFIC_CONTROL,JUNCTION_MANAGEMENT,GREEN_CORRIDOR'
    }
  });

  await prisma.trafficPoliceProfile.upsert({
    where: { userId: officer2.id },
    update: {
      dutyStatus: 'ON_DUTY',
      dutyStatusUpdatedAt: new Date(),
      currentLatitude: 22.7250,
      currentLongitude: 75.8600,
      currentLocationAccuracyM: 18,
      currentLocationUpdatedAt: new Date(),
      baseLatitude: 22.7250,
      baseLongitude: 75.8600,
      baseLabel: 'South Zone Station (Indore)'
    },
    create: {
      userId: officer2.id,
      badgeNumber: 'TP-1002',
      department: 'City Traffic Control - South Zone',
      isActive: true,
      dutyStatus: 'ON_DUTY',
      dutyStatusUpdatedAt: new Date(),
      currentLatitude: 22.7250,
      currentLongitude: 75.8600,
      currentLocationAccuracyM: 18,
      currentLocationUpdatedAt: new Date(),
      baseLatitude: 22.7250,
      baseLongitude: 75.8600,
      baseLabel: 'South Zone Station (Indore)',
      qualifications: 'TRAFFIC_CONTROL,JUNCTION_MANAGEMENT,GREEN_CORRIDOR'
    }
  });

  // Provider profile (created before the ambulance so the vehicle can be
  // linked to its owner as soon as it exists).
  const providerProfile = await prisma.ambulanceProvider.upsert({
    where: { userId: providerUser.id },
    update: {},
    create: {
      userId: providerUser.id,
      name: 'City Emergency Services',
      contactPhone: '+919876543215',
      contactEmail: 'provider@test.com',
      isActive: true
    }
  });

  // Create 2 ambulances (idempotent)
  const ambulance1 = await prisma.ambulance.upsert({
    where: { callSign: 'AMB-001' },
    update: {
      providerId: providerProfile.id
    },
    create: {
      callSign: 'AMB-001',
      type: 'ALS',
      providerId: providerProfile.id,
      providerName: 'City Emergency Services',
      currentLat: 22.7196,
      currentLng: 75.8577,
      capabilities: 'CARDIAC,TRAUMA,BLS,ALS',
      status: 'AVAILABLE',
      isActive: true
    }
  });

  const ambulance2 = await prisma.ambulance.upsert({
    where: { callSign: 'AMB-002' },
    update: {
      providerId: providerProfile.id
    },
    create: {
      callSign: 'AMB-002',
      type: 'BLS',
      providerId: providerProfile.id,
      providerName: 'City Emergency Services',
      currentLat: 22.7250,
      currentLng: 75.8600,
      capabilities: 'BLS,OXYGEN',
      status: 'AVAILABLE',
      isActive: true
    }
  });

  console.log('Ambulances ready:', ambulance1.id, ambulance2.id);

  // Create operator profiles linked to ambulances (idempotent)
  await prisma.operatorProfile.upsert({
    where: { userId: operator.id },
    update: {},
    create: {
      userId: operator.id,
      ambulanceId: ambulance1.id,
      isActive: true,
      qualifications: 'CARDIAC,TRAUMA,BLS,ALS,PEDIATRICS'
    }
  });

  // Create seeded junctions in Indore (idempotent by name)
  const junctionDefinitions = [
    {
      name: 'Palasia Junction',
      description: 'Major junction at Palasia Square, Indore',
      latitude: 22.7196,
      longitude: 75.8577,
      approachDirections: 'NORTH,SOUTH,EAST,WEST',
      signalState: 'RED'
    },
    {
      name: 'MG Road Junction',
      description: 'Key junction on MG Road, Indore',
      latitude: 22.7250,
      longitude: 75.8600,
      approachDirections: 'NORTH,SOUTH,EAST,WEST',
      signalState: 'GREEN'
    },
    {
      name: 'Station Road Junction',
      description: 'Railway station approach junction, Indore',
      latitude: 22.7300,
      longitude: 75.8650,
      approachDirections: 'NORTH,SOUTH',
      signalState: 'MANUAL'
    }
  ];

  for (const def of junctionDefinitions) {
    const existingJunction = await prisma.junction.findFirst({ where: { name: def.name } });
    if (existingJunction) {
      await prisma.junction.update({
        where: { id: existingJunction.id },
        data: {
          description: def.description,
          latitude: def.latitude,
          longitude: def.longitude,
          approachDirections: def.approachDirections,
          signalState: def.signalState
        }
      });
    } else {
      await prisma.junction.create({ data: def });
    }
  }

  const junctions = await prisma.junction.findMany({ orderBy: { name: 'asc' } });
  console.log('Junctions ready:', junctions.map(j => j.name));

  // Create an active test emergency with an accepted assignment (idempotent by patient + status check)
  const existingActiveEmergency = await prisma.emergency.findFirst({
    where: {
      patientId: patient.id,
      status: 'AMBULANCE_ASSIGNED'
    },
    include: { assignment: true }
  });

  let emergency = existingActiveEmergency;

  if (!emergency) {
    // Clean up any previous seeded emergencies/corridors for this patient
    const previousEmergencies = await prisma.emergency.findMany({
      where: { patientId: patient.id }
    });

    for (const prev of previousEmergencies) {
      await prisma.corridorEvent.deleteMany({ where: { corridor: { emergencyId: prev.id } } });
      await prisma.corridor.deleteMany({ where: { emergencyId: prev.id } });
      await prisma.clearanceTaskEvent.deleteMany({ where: { clearanceTask: { emergencyId: prev.id } } });
      await prisma.clearanceTask.deleteMany({ where: { emergencyId: prev.id } });
      await prisma.routeSegment.deleteMany({ where: { emergencyId: prev.id } });
      await prisma.emergencyEvent.deleteMany({ where: { emergencyId: prev.id } });
      await prisma.assignment.deleteMany({ where: { emergencyId: prev.id } });
      await prisma.emergency.delete({ where: { id: prev.id } });
    }

    emergency = await prisma.emergency.create({
      data: {
        type: 'CARDIAC',
        priority: 'P1',
        status: 'AMBULANCE_ASSIGNED',
        patientId: patient.id,
        assessment: JSON.stringify({
          consciousness: 'YES',
          breathing: 'DIFFICULTY',
          bleeding: 'NONE',
          ageGroup: 'ADULT'
        }),
        location: JSON.stringify({
          latitude: 22.7196,
          longitude: 75.8577,
          address: 'Palasia Square, Indore, Madhya Pradesh'
        }),
        hospitalLocation: JSON.stringify({
          latitude: 22.7250,
          longitude: 75.8600,
          address: 'City General Hospital, Indore'
        }),
        pickupLat: 22.7196,
        pickupLng: 75.8577,
        patientPhone: '+919876543210',
        assignedAmbulanceId: ambulance1.id,
        assignedOperatorId: operator.id,
        assignedAt: new Date(),
        notes: 'Seeded demo emergency for traffic clearance workflow'
      }
    });

    await prisma.assignment.create({
      data: {
        emergencyId: emergency.id,
        operatorId: operator.id,
        ambulanceId: ambulance1.id,
        assignmentStatus: 'ACCEPTED',
        currentTripState: 'EN_ROUTE_TO_PATIENT',
        assignedAt: new Date(),
        acceptedAt: new Date(),
        startedAt: new Date()
      }
    });
  } else {
    // Clear any corridor data left over from earlier end-to-end test runs so
    // re-seeding stays deterministic (multiple corridors per emergency can
    // accumulate while exercising the workflow manually).
    await prisma.corridorEvent.deleteMany({ where: { corridor: { emergencyId: emergency.id } } });
    await prisma.clearanceTaskEvent.deleteMany({ where: { clearanceTask: { emergencyId: emergency.id } } });
    await prisma.clearanceTask.deleteMany({ where: { emergencyId: emergency.id } });
    await prisma.routeSegment.deleteMany({ where: { emergencyId: emergency.id } });
    await prisma.corridor.deleteMany({ where: { emergencyId: emergency.id } });
    await prisma.assignmentDecision.deleteMany({ where: { emergencyId: emergency.id } });

    // Also drop terminal emergencies left behind by manual end-to-end runs so
    // the seeded demo set stays clean and repeatable.
    const staleEmergencies = await prisma.emergency.findMany({
      where: {
        patientId: patient.id,
        id: { not: emergency.id },
        status: { in: ['COMPLETED', 'CANCELLED'] }
      }
    });

    for (const stale of staleEmergencies) {
      await prisma.corridorEvent.deleteMany({ where: { corridor: { emergencyId: stale.id } } });
      await prisma.clearanceTaskEvent.deleteMany({ where: { clearanceTask: { emergencyId: stale.id } } });
      await prisma.clearanceTask.deleteMany({ where: { emergencyId: stale.id } });
      await prisma.routeSegment.deleteMany({ where: { emergencyId: stale.id } });
      await prisma.corridor.deleteMany({ where: { emergencyId: stale.id } });
      await prisma.assignmentDecision.deleteMany({ where: { emergencyId: stale.id } });
      await prisma.emergencyEvent.deleteMany({ where: { emergencyId: stale.id } });
      await prisma.assignment.deleteMany({ where: { emergencyId: stale.id } });
      await prisma.emergency.delete({ where: { id: stale.id } });
    }
  }

  if (!emergency) {
    throw new Error('Failed to create or find seeded emergency');
  }

  console.log('Active test emergency:', emergency.id);

  // Create the TO_PATIENT corridor with ordered segments. Officers are chosen by
  // the location-aware ranking inside activateCorridorPhase rather than being
  // pre-baked here, so the seed exercises the real algorithm.
  const { buildDemoCorridorSegments, activateCorridorPhase } = await import('../src/utils/corridor.js');
  const segments = await buildDemoCorridorSegments('TO_PATIENT');
  await activateCorridorPhase(emergency.id, 'TO_PATIENT', segments);

  console.log('Seeded corridor segments:', segments.length);

  console.log('\nSeeding complete!\n');
  console.log('Test accounts:');
  console.log('  Patient:        patient@test.com    / demo1234');
  console.log('  Operator:       operator@test.com   / demo1234');
  console.log('  Admin:          admin@test.com     / demo1234');
  console.log('  Provider:       provider@test.com   / demo1234');
  console.log('  Traffic Police: traffic1@test.com   / demo1234  (Officer Priya Sharma)');
  console.log('  Traffic Police: traffic2@test.com   / demo1234  (Officer Rahul Verma)');
  console.log('\nSeeded ambulances: AMB-001 (ALS), AMB-002 (BLS)');
  console.log('Seeded junctions: Palasia Junction, MG Road Junction, Station Road Junction (Indore)');
  console.log(`Seeded active emergency: ${emergency.id} with EN_ROUTE_TO_PATIENT trip state`);
  console.log('\nNote: corridor tasks are assigned by proximity to each junction (location-aware ranking).');
  console.log('Junction signal states are SIMULATED visual states only.');
}

main()
  .catch((e) => {
    console.error(e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });