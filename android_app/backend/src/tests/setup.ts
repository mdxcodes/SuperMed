import { prisma } from '../lib/prisma.js';
import { beforeAll, afterAll, beforeEach } from 'vitest';
import { setSystemUserIdForTest, clearSystemUserIdCache } from '../utils/systemUser.js';

export { prisma };

let systemUserId: string;

beforeAll(async () => {
  await prisma.$executeRaw`PRAGMA foreign_keys = ON`;
  
  // Create system user for event logging
  const systemUser = await prisma.user.upsert({
    where: { email: 'system@internal' },
    update: {},
    create: {
      email: 'system@internal',
      passwordHash: 'system',
      name: 'System',
      role: 'ADMIN',
      isActive: true
    }
  });
  systemUserId = systemUser.id;
  setSystemUserIdForTest(systemUserId);
});

afterAll(async () => {
  clearSystemUserIdCache();
  await prisma.$disconnect();
});

beforeEach(async () => {
 // Clean database before each test (but keep system user)
 // AuditLog is cleared first: it holds a RESTRICT foreign key to User, so any
 // audit row would otherwise block user deletion. Deleting in this order also
 // proves the constraint behaves as designed.
 await prisma.auditLog.deleteMany();
 await prisma.refreshToken.deleteMany();
 await prisma.realtimeSubscription.deleteMany();
 await prisma.realtimeSession.deleteMany();
 await prisma.ambulanceInspection.deleteMany();
 await prisma.equipment.deleteMany();
 await prisma.ambulanceProvider.deleteMany();
 await prisma.corridorEvent.deleteMany();
 await prisma.assignmentDecision.deleteMany();
 await prisma.clearanceTaskEvent.deleteMany();
 await prisma.clearanceTask.deleteMany();
 await prisma.routeSegment.deleteMany();
 await prisma.corridor.deleteMany();
 await prisma.emergencyEvent.deleteMany();
 await prisma.assignment.deleteMany();
 await prisma.emergency.deleteMany();
 await prisma.operatorProfile.deleteMany();
 await prisma.trafficPoliceProfile.deleteMany();
 await prisma.junction.deleteMany();
 await prisma.ambulance.deleteMany();
 await prisma.user.deleteMany({
   where: { email: { not: 'system@internal' } }
 });
});

// Export system user ID for tests
export const getSystemUserId = () => systemUserId;

// Test utilities
export const createTestUser = async (overrides: Partial<{
  email: string;
  name: string;
  role: string;
  password: string;
}> = {}) => {
  const bcrypt = await import('bcryptjs');
  const passwordHash = await bcrypt.default.hash(overrides.password || 'password123', 10);
  
  return prisma.user.create({
    data: {
      email: overrides.email || `test-${Date.now()}@test.com`,
      passwordHash,
      name: overrides.name || 'Test User',
      role: overrides.role || 'PATIENT',
      isActive: true
    }
  });
};

export const createTestAmbulance = async (overrides: Partial<{
  callSign: string;
  type: string;
  status: string;
  providerId: string;
  heading: number;
}> = {}) => {
  return prisma.ambulance.create({
    data: {
      callSign: overrides.callSign || `AMB-${Date.now()}`,
      type: overrides.type || 'ALS',
      providerName: 'Test Provider',
      currentLat: 37.7749,
      currentLng: -122.4194,
      heading: overrides.heading || 0,
      capabilities: 'BLS,ALS',
      status: overrides.status || 'AVAILABLE',
      isActive: true
    }
  });
};

export const createTestOperator = async (userId: string, ambulanceId: string) => {
  return prisma.operatorProfile.create({
    data: {
      userId,
      ambulanceId,
      isActive: true,
      qualifications: 'BLS,ALS'
    }
  });
};

/**
 * Creates an on-duty traffic officer with a fresh current location by default.
 * `locationAgeMs` can be used to make the measurement stale on purpose.
 */
export const createTestTrafficPolice = async (
  userId: string,
  overrides: Partial<{
    badgeNumber: string;
    department: string;
    dutyStatus: string;
    isActive: boolean;
    currentLatitude: number;
    currentLongitude: number;
    currentLocationAccuracyM: number;
    currentLocationUpdatedAt: Date | null;
    baseLatitude: number;
    baseLongitude: number;
    baseLabel: string;
  }> = {}
) => {
  const updatedAt = overrides.currentLocationUpdatedAt !== undefined
    ? overrides.currentLocationUpdatedAt
    : new Date();

  return prisma.trafficPoliceProfile.create({
    data: {
      userId,
      badgeNumber: overrides.badgeNumber || `TP-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      department: overrides.department || 'Test Traffic Department',
      isActive: overrides.isActive ?? true,
      dutyStatus: overrides.dutyStatus ?? 'ON_DUTY',
      currentLatitude: overrides.currentLatitude,
      currentLongitude: overrides.currentLongitude,
      currentLocationAccuracyM: overrides.currentLocationAccuracyM,
      currentLocationUpdatedAt: overrides.currentLatitude !== undefined ? updatedAt : null,
      baseLatitude: overrides.baseLatitude,
      baseLongitude: overrides.baseLongitude,
      baseLabel: overrides.baseLabel,
      qualifications: 'TRAFFIC_CONTROL'
    }
  });
};

export const createTestJunction = async (overrides: Partial<{
  name: string;
  description: string;
  latitude: number;
  longitude: number;
  approachDirections: string;
  signalState: string;
}> = {}) => {
  return prisma.junction.create({
    data: {
      name: overrides.name || `Junction-${Date.now()}`,
      description: overrides.description || 'Test junction',
      latitude: overrides.latitude ?? 37.7749,
      longitude: overrides.longitude ?? -122.4194,
      approachDirections: overrides.approachDirections || 'NORTH,SOUTH,EAST,WEST',
      signalState: overrides.signalState || 'RED',
      isActive: true
    }
  });
};

export const createTestCorridor = async (emergencyId: string, overrides: Partial<{
  currentRoutePhase: string;
  corridorStatus: string;
}> = {}) => {
  return prisma.corridor.create({
    data: {
      emergencyId,
      currentRoutePhase: overrides.currentRoutePhase || 'TO_PATIENT',
      corridorStatus: overrides.corridorStatus || 'ACTIVE'
    }
  });
};

export const createTestRouteSegment = async (
  corridorId: string,
  emergencyId: string,
  overrides: Partial<{
    routePhase: string;
    sequenceOrder: number;
    junctionId: string;
    name: string;
    status: string;
    assignedOfficerId: string;
    ambulanceEtaMinutes: number;
    startLat: number;
    startLng: number;
    endLat: number;
    endLng: number;
  }> = {}
) => {
  return prisma.routeSegment.create({
    data: {
      corridorId,
      emergencyId,
      routePhase: overrides.routePhase || 'TO_PATIENT',
      sequenceOrder: overrides.sequenceOrder ?? 1,
      junctionId: overrides.junctionId,
      name: overrides.name || `Segment ${overrides.sequenceOrder ?? 1}`,
      status: overrides.status || 'PENDING',
      assignedOfficerId: overrides.assignedOfficerId,
      ambulanceEtaMinutes: overrides.ambulanceEtaMinutes,
      startLat: overrides.startLat ?? 37.7749,
      startLng: overrides.startLng ?? -122.4194,
      endLat: overrides.endLat ?? 37.7750,
      endLng: overrides.endLng ?? -122.4195
    }
  });
};

export const createTestClearanceTask = async (
  routeSegmentId: string,
  emergencyId: string,
  assignedOfficerId: string,
  overrides: Partial<{
    taskStatus: string;
    notifiedAt: Date;
    preparedAt: Date;
    clearedAt: Date;
  }> = {}
) => {
  return prisma.clearanceTask.create({
    data: {
      routeSegmentId,
      emergencyId,
      assignedOfficerId,
      taskStatus: overrides.taskStatus || 'PENDING',
      notifiedAt: overrides.notifiedAt ?? new Date(),
      preparedAt: overrides.preparedAt,
      clearedAt: overrides.clearedAt
    }
  });
};

export const createTestEmergency = async (patientId: string, overrides: any = {}) => {
  return prisma.emergency.create({
    data: {
      type: overrides.type || 'CARDIAC',
      priority: overrides.priority || 'P1',
      status: overrides.status || 'REQUESTED',
      patientId,
      assessment: JSON.stringify(overrides.assessment || {
        consciousness: 'YES',
        breathing: 'NORMAL',
        bleeding: 'NONE',
        ageGroup: 'ADULT'
      }),
      location: JSON.stringify(overrides.location || {
        latitude: 37.7749,
        longitude: -122.4194,
        address: 'Test Location'
      }),
      patientPhone: '+15551234567',
      ...overrides
    }
  });
};

export const createTestAssignment = async (emergencyId: string, operatorId: string, ambulanceId: string, overrides: any = {}) => {
  return prisma.assignment.create({
    data: {
      emergencyId,
      operatorId,
      ambulanceId,
      assignmentStatus: overrides.assignmentStatus || 'PENDING',
      currentTripState: overrides.currentTripState || 'ASSIGNED',
      ...overrides
    }
  });
};

export const generateTestToken = (userId: string, role: string) => {
  const jwt = require('jsonwebtoken');
  return jwt.sign(
    { userId, email: 'test@test.com', role },
    'test-secret-key-for-testing',
    { expiresIn: '15m' }
  );
};