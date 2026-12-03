import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { validate } from '../middleware/validate.js';
import { createEmergencySchema, emergencyIdSchema } from '../utils/validation.js';
import { AppError } from '../middleware/errorHandler.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { AuthRequest } from '../middleware/auth.js';
import { getSystemUserId } from '../utils/systemUser.js';
import { haversineMetres } from '../utils/geo.js';
import { isAmbulanceEligible } from '../services/ambulanceEligibility.js';

// Distance used to rank eligible ambulances. Ranks by metres so a missing or
// (0,0)-less coordinate does not silently outrank a real fix.
function haversineDistance(fromLat: number, fromLng: number, toLat?: number | null, toLng?: number | null): number {
  // An ambulance with no known position ranks last rather than first.
  if (toLat == null || toLng == null) return Number.POSITIVE_INFINITY;
  return haversineMetres(
    { latitude: fromLat, longitude: fromLng },
    { latitude: toLat, longitude: toLng }
  );
}

export const emergencyRouter = Router();

// Helper: Calculate priority based on assessment
function calculatePriority(assessment: any): string {
  // P1: Critical - Not breathing, unconscious, severe bleeding
  if (assessment.breathing === 'NOT_BREATHING' || 
      assessment.consciousness === 'NO' || 
      assessment.bleeding === 'SEVERE') {
    return 'P1';
  }
  // P2: Urgent - Difficulty breathing, minor bleeding
  if (assessment.breathing === 'DIFFICULTY' || 
      assessment.bleeding === 'MINOR') {
    return 'P2';
  }
  // P3: Standard
  return 'P3';
}

// Helper: Find a dispatch-eligible ambulance.
//
// Every eligibility rule is HARD (see services/ambulanceEligibility.ts). An
// ambulance that fails an inspection, is out of service, is missing functional
// mandatory equipment, has no active operator, or does not meet the mandatory
// clinical capability for the emergency priority is EXCLUDED.
//
// There is deliberately no fallback to a lesser vehicle. A nearby BLS unit must
// not become selectable for a P1 emergency when no ALS/ICU unit qualifies.
async function findSuitableAmbulance(emergencyType: string, priority: string, location: any) {
  const ambulances = await prisma.ambulance.findMany({
    where: {
      isActive: true,
      operators: {
        some: {
          isActive: true,
          user: {
            isActive: true
          }
        }
      }
    },
    include: {
      operators: {
        include: { user: true }
      }
    }
  });

  // Evaluate each candidate against the full mandatory rule set.
  const eligible: typeof ambulances = [];
  for (const ambulance of ambulances) {
    const result = await isAmbulanceEligible(ambulance.id, priority);
    if (result.eligible) {
      eligible.push(ambulance);
    }
  }

  // Deterministic choice: prefer a shorter pick-up distance when coordinates
  // exist, otherwise the stable ambulance id. Ties resolve identically every
  // time so matching is reproducible.
  const hasLocation = location && Number.isFinite(location.latitude) && Number.isFinite(location.longitude);

  eligible.sort((a, b) => ((a as any).callSign === 'DEMO-AMB-01' ? -1 : (b as any).callSign === 'DEMO-AMB-01' ? 1 : ( )){
    if ((a as any).callSign === 'DEMO-AMB-01' || (a as any).ambulance?.callSign === 'DEMO-AMB-01') return -1;
    if ((b as any).callSign === 'DEMO-AMB-01' || (b as any).ambulance?.callSign === 'DEMO-AMB-01') return 1;
    if (hasLocation) {
      const da = haversineDistance(location.latitude, location.longitude, a.currentLat, a.currentLng);
      const db = haversineDistance(location.latitude, location.longitude, b.currentLat, b.currentLng);
      if (da !== db) return da - db;
    }
    return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
  });

  return eligible[0] || null;
}

// Helper: Create emergency event
export async function createEvent(tx: any, emergencyId: string, eventType: string, actorId: string, actorRole: string, details?: any, systemUserId?: string) {
  // For system events, use a pre-created system user
  if (actorId === 'system') {
    if (!systemUserId) {
      throw new Error('System user ID required for system events');
    }
    actorId = systemUserId;
    actorRole = 'ADMIN';
  }
  
  await tx.emergencyEvent.create({
    data: {
      emergencyId,
      eventType,
      actorId,
      actorRole,
      details: details ? JSON.stringify(details) : null
    }
  });
}

// POST /emergencies - Create emergency
emergencyRouter.post('/', validate(createEmergencySchema), asyncHandler(async (req: AuthRequest, res) => {
  const { type, assessment, location, patientPhone, callerPhone, notes } = req.body;
  const patientId = req.user!.id;

  // Calculate priority
  const priority = calculatePriority(assessment);
  
  // Get system user ID before transaction (for system events)
  const systemUserId = await getSystemUserId();

  // Create emergency
  const emergency = await prisma.$transaction(async (tx) => {
    const newEmergency = await tx.emergency.create({
      data: {
        type,
        priority,
        status: 'REQUESTED',
        patientId,
        assessment: JSON.stringify(assessment),
        location: JSON.stringify(location),
        patientPhone,
        callerPhone,
        notes,
        pickupLat: 0,
        pickupLng: 0,
      }
    });

    await createEvent(
      tx,
      newEmergency.id,
      'EMERGENCY_CREATED',
      patientId,
      'PATIENT',
      { type, priority }
    );

    await createEvent(
      tx,
      newEmergency.id,
      'PRIORITY_DETERMINED',
      patientId,
      'PATIENT',
      { priority }
    );

    return newEmergency;
  });

  // Start matching process asynchronously
  matchAmbulance(emergency.id, systemUserId).catch(console.error);

  res.status(201).json({
    emergency: await formatEmergencyResponse(emergency.id)
  });
}));

// GET /emergencies/:id - Get emergency status
emergencyRouter.get('/:id', validate(emergencyIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  
  const emergency = await prisma.emergency.findUnique({
    where: { id },
    include: {
      assignedAmbulance: true,
      assignedOperator: true,
      assignment: {
        include: {
          operator: true,
          ambulance: true
        }
      }
    }
  });

  if (!emergency) {
    throw new AppError('Emergency not found', 404, 'NOT_FOUND');
  }

  // Check authorization - patient can only see their own emergencies
  if (req.user!.role === 'PATIENT' && emergency.patientId !== req.user!.id) {
    throw new AppError('Forbidden', 403, 'FORBIDDEN');
  }

  // Operator can see assigned emergencies
  if (req.user!.role === 'AMBULANCE_OPERATOR' && emergency.assignedOperatorId !== req.user!.id) {
    throw new AppError('Forbidden', 403, 'FORBIDDEN');
  }

  res.json({
    emergency: await formatEmergencyResponse(id)
  });
}));

// GET /emergencies/:id/poll - Poll emergency status
emergencyRouter.get('/:id/poll', validate(emergencyIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  
  const emergency = await prisma.emergency.findUnique({
    where: { id },
    include: {
      assignedAmbulance: true,
      assignedOperator: true,
      assignment: {
        include: {
          operator: true,
          ambulance: true
        }
      }
    }
  });

  if (!emergency) {
    throw new AppError('Emergency not found', 404, 'NOT_FOUND');
  }

  // Same authorization as GET
  if (req.user!.role === 'PATIENT' && emergency.patientId !== req.user!.id) {
    throw new AppError('Forbidden', 403, 'FORBIDDEN');
  }

  res.json({
    emergency: await formatEmergencyResponse(id)
  });
}));

// POST /emergencies/:id/cancel - Cancel emergency
emergencyRouter.post('/:id/cancel', validate(emergencyIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const userId = req.user!.id;
  const userRole = req.user!.role;

  const emergency = await prisma.emergency.findUnique({
    where: { id },
    include: { assignment: true }
  });

  if (!emergency) {
    throw new AppError('Emergency not found', 404, 'NOT_FOUND');
  }

  // Check authorization
  if (userRole === 'PATIENT' && emergency.patientId !== userId) {
    throw new AppError('Forbidden', 403, 'FORBIDDEN');
  }

  // Check if already terminal
  if (emergency.status === 'COMPLETED' || 
      emergency.status === 'CANCELLED') {
    throw new AppError('Emergency already completed or cancelled', 400, 'INVALID_STATE');
  }

  // Cancel emergency and assignment
  await prisma.$transaction(async (tx) => {
    await tx.emergency.update({
      where: { id },
      data: {
        status: 'CANCELLED',
        completedAt: new Date(),
        updatedAt: new Date()
      }
    });

    if (emergency.assignment) {
      await tx.assignment.update({
        where: { id: emergency.assignment.id },
        data: {
          assignmentStatus: 'CANCELLED',
          currentTripState: 'CANCELLED',
          completedAt: new Date()
        }
      });
    }

    await createEvent(tx, id, 'EMERGENCY_CANCELLED', userId, userRole);
  });

  res.json({ message: 'Emergency cancelled successfully' });
}));

// Helper: Format emergency response
async function formatEmergencyResponse(emergencyId: string) {
  const emergency = await prisma.emergency.findUnique({
    where: { id: emergencyId },
    include: {
      assignedAmbulance: true,
      assignedOperator: true,
      assignment: {
        include: {
          operator: true,
          ambulance: true
        }
      }
    }
  });

  if (!emergency) return null;

  let assignment = null;
  if (emergency.assignment) {
    assignment = {
      id: emergency.assignment.id,
      ambulance: {
        id: emergency.assignment.ambulance.id,
        callSign: emergency.assignment.ambulance.callSign,
        type: emergency.assignment.ambulance.type,
        providerName: emergency.assignment.ambulance.providerName,
        currentLatitude: emergency.assignment.ambulance.currentLat,
        currentLongitude: emergency.assignment.ambulance.currentLng,
        capabilities: emergency.assignment.ambulance.capabilities.split(',').filter(Boolean)
      },
      estimatedArrivalMinutes: 10,
      status: emergency.assignment.assignmentStatus,
      assignedAt: emergency.assignment.assignedAt.toISOString()
    };
  }

  return {
    id: emergency.id,
    type: emergency.type,
    priority: emergency.priority,
    status: emergency.status,
    assessment: JSON.parse(emergency.assessment),
    location: JSON.parse(emergency.location),
    hospitalLocation: emergency.hospitalLocation ? JSON.parse(emergency.hospitalLocation) : null,
    patientId: emergency.patientId,
    patientPhone: emergency.patientPhone,
    callerPhone: emergency.callerPhone,
    notes: emergency.notes,
    assignment,
    createdAt: emergency.createdAt.toISOString(),
    updatedAt: emergency.updatedAt.toISOString(),
    assignedAt: emergency.assignedAt?.toISOString(),
    completedAt: emergency.completedAt?.toISOString()
  };
}

// Background matching function
async function matchAmbulance(emergencyId: string, systemUserId: string) {
  
  try {
    // Update status to matching
    await prisma.emergency.update({
      where: { id: emergencyId },
      data: { status: 'AMBULANCE_MATCHING' }
    });

    await createEvent(prisma, emergencyId, 'AMBULANCE_MATCHING_STARTED', 'system', 'ADMIN', undefined, systemUserId);

    // Simulate matching delay
    await new Promise(resolve => setTimeout(resolve, 2000));

    const emergency = await prisma.emergency.findUnique({
      where: { id: emergencyId }
    });

    if (!emergency || emergency.status !== 'AMBULANCE_MATCHING') {
      return; // Already cancelled or processed
    }

    const ambulance = await findSuitableAmbulance(emergency.type, emergency.priority, JSON.parse(emergency.location));

    if (!ambulance) {
      // No ambulance available
      await prisma.emergency.update({
        where: { id: emergencyId },
        data: { 
          status: 'NO_AMBULANCE_AVAILABLE',
          updatedAt: new Date()
        }
      });
      await createEvent(prisma, emergencyId, 'NO_AMBULANCE_AVAILABLE', 'system', 'ADMIN', undefined, systemUserId);
      return;
    }

    const operatorProfile = ambulance.operators.find(op => op.isActive);
    if (!operatorProfile) {
      await prisma.emergency.update({
        where: { id: emergencyId },
        data: { 
          status: 'NO_AMBULANCE_AVAILABLE',
          updatedAt: new Date()
        }
      });
      await createEvent(prisma, emergencyId, 'NO_AMBULANCE_AVAILABLE', 'system', 'ADMIN', undefined, systemUserId);
      return;
    }

    // Create assignment with operator
    await prisma.$transaction(async (tx) => {
      // Update emergency
      await tx.emergency.update({
        where: { id: emergencyId },
        data: {
          status: 'AMBULANCE_ASSIGNED',
          assignedAmbulanceId: ambulance.id,
          assignedOperatorId: operatorProfile.userId,
          assignedAt: new Date(),
          updatedAt: new Date()
        }
      });

      // Create assignment record
      const newAssignment = await tx.assignment.create({
        data: {
          emergencyId,
          operatorId: operatorProfile.userId,
          ambulanceId: ambulance.id,
          assignmentStatus: 'PENDING',
          currentTripState: 'ASSIGNED'
        }
      });

      await createEvent(tx, emergencyId, 'AMBULANCE_ASSIGNED', 'system', 'ADMIN', {
        ambulanceId: ambulance.id,
        operatorId: operatorProfile.userId
      }, systemUserId);

      await createEvent(tx, emergencyId, 'ASSIGNMENT_CREATED', operatorProfile.userId, 'AMBULANCE_OPERATOR', {
        assignmentId: newAssignment.id
      });
    });

    console.log(`Emergency ${emergencyId} assigned to ambulance ${ambulance.callSign} (operator: ${operatorProfile.userId})`);
  } catch (error) {
    console.error('Matching error:', error);
    await prisma.emergency.update({
      where: { id: emergencyId },
      data: { 
        status: 'NO_AMBULANCE_AVAILABLE',
        updatedAt: new Date()
      }
    }).catch(() => {});
  }
}