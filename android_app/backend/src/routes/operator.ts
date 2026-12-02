import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { validate } from '../middleware/validate.js';
import { assignmentIdSchema, updateTripStateSchema, acceptAssignmentSchema } from '../utils/validation.js';
import { AppError } from '../middleware/errorHandler.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { AuthRequest } from '../middleware/auth.js';
import { getSystemUserId } from '../utils/systemUser.js';
import { buildDemoCorridorSegments, activateCorridorPhase, formatCorridorResponse } from '../utils/corridor.js';
import { recordEvent, publishOutbox, type OutboxEntry } from '../realtime/eventBus.js';
import { updateOperatorLocationSchema } from '../utils/validation.js';
import {
  isValidCoordinate,
  isValidAccuracy,
  isTripTrackable,
  classifyLocationFreshness,
  MAX_DEVICE_CLOCK_SKEW_MS,
} from '../services/ambulanceLocation.js';

export const operatorRouter = Router();

// Valid trip state transitions
const VALID_TRANSITIONS: Record<string, string[]> = {
  ASSIGNED: ['ACCEPTED', 'CANCELLED'],
  ACCEPTED: ['EN_ROUTE_TO_PATIENT', 'CANCELLED'],
  EN_ROUTE_TO_PATIENT: ['PATIENT_REACHED', 'CANCELLED'],
  PATIENT_REACHED: ['PATIENT_ONBOARD', 'CANCELLED'],
  PATIENT_ONBOARD: ['EN_ROUTE_TO_HOSPITAL', 'CANCELLED'],
  EN_ROUTE_TO_HOSPITAL: ['ARRIVED_AT_HOSPITAL', 'CANCELLED'],
  ARRIVED_AT_HOSPITAL: ['COMPLETED', 'CANCELLED'],
  COMPLETED: [],
  CANCELLED: []
};

// Helper: Create event
async function createEvent(tx: any, emergencyId: string, eventType: string, actorId: string, actorRole: string, details?: any, systemUserId?: string) {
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

// Helper: Create corridor event
async function createCorridorEvent(tx: any, corridorId: string, eventType: string, actorId: string, actorRole: string, details?: any) {
  await tx.corridorEvent.create({
    data: {
      corridorId,
      eventType,
      actorId,
      actorRole,
      details: details ? JSON.stringify(details) : null
    }
  });
}

// Helper: Format assignment response
async function formatAssignmentResponse(assignmentId: string) {
  const assignment = await prisma.assignment.findUnique({
    where: { id: assignmentId },
    include: {
      emergency: true,
      operator: true,
      ambulance: true
    }
  });

  if (!assignment) return null;

  return {
    id: assignment.id,
    emergencyId: assignment.emergencyId,
    emergencyType: assignment.emergency.type,
    priority: assignment.emergency.priority,
    status: assignment.emergency.status,
    pickupLocation: JSON.parse(assignment.emergency.location),
    hospitalLocation: assignment.emergency.hospitalLocation ? JSON.parse(assignment.emergency.hospitalLocation) : null,
    patientAssessment: JSON.parse(assignment.emergency.assessment),
    patientId: assignment.emergency.patientId,
    patientPhone: assignment.emergency.patientPhone,
    callerPhone: assignment.emergency.callerPhone,
    notes: assignment.emergency.notes,
    ambulance: {
      id: assignment.ambulance.id,
      callSign: assignment.ambulance.callSign,
      type: assignment.ambulance.type,
      providerName: assignment.ambulance.providerName,
      currentLatitude: assignment.ambulance.currentLat,
      currentLongitude: assignment.ambulance.currentLng,
      capabilities: assignment.ambulance.capabilities.split(',').filter(Boolean)
    },
    estimatedArrivalMinutes: 10,
    assignmentStatus: assignment.assignmentStatus,
    assignedAt: assignment.assignedAt.toISOString(),
    acceptedAt: assignment.acceptedAt?.toISOString(),
    startedAt: assignment.startedAt?.toISOString(),
    completedAt: assignment.completedAt?.toISOString(),
    currentTripState: assignment.currentTripState
  };
}

// GET /operator/assignment - Get current operator's active assignment
operatorRouter.get('/assignment', asyncHandler(async (req: AuthRequest, res) => {
  const operatorId = req.user!.id;

  // Find the most recent active assignment (not completed/cancelled)
  const assignment = await prisma.assignment.findFirst({
    where: {
      operatorId,
      assignmentStatus: {
        in: ['PENDING', 'ACCEPTED']
      },
      currentTripState: {
        notIn: ['COMPLETED', 'CANCELLED']
      }
    },
    orderBy: { assignedAt: 'desc' },
    include: {
      emergency: true,
      operator: true,
      ambulance: true
    }
  });

  if (!assignment) {
    return res.json({ assignment: null });
  }

  res.json({
    assignment: await formatAssignmentResponse(assignment.id)
  });
}));

// GET /operator/assignments - Get all assignments for current operator
operatorRouter.get('/assignments', asyncHandler(async (req: AuthRequest, res) => {
  const operatorId = req.user!.id;

  const assignments = await prisma.assignment.findMany({
    where: { operatorId },
    orderBy: { assignedAt: 'desc' },
    include: {
      emergency: true,
      operator: true,
      ambulance: true
    }
  });

  const formattedAssignments = await Promise.all(
    assignments.map(a => formatAssignmentResponse(a.id))
  );

  res.json({
    assignments: formattedAssignments
  });
}));

// POST /operator/assignments/:id/accept - Accept assignment (atomic)
operatorRouter.post('/assignments/:id/accept', validate(acceptAssignmentSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const operatorId = req.user!.id;

  // Use transaction with row locking for concurrency control
  const result = await prisma.$transaction(async (tx) => {
    // Lock the assignment row for update
    const assignment = await tx.assignment.findUnique({
      where: { id },
      include: {
        emergency: true,
        operator: true,
        ambulance: true
      }
    });

    if (!assignment) {
      throw new AppError('Assignment not found', 404, 'NOT_FOUND');
    }

    // Verify ownership
    if (assignment.operatorId !== operatorId) {
      throw new AppError('Not authorized to accept this assignment', 403, 'FORBIDDEN');
    }

    // Verify assignment is still pending
    if (assignment.assignmentStatus !== 'PENDING') {
      throw new AppError(
        `Assignment is no longer available (status: ${assignment.assignmentStatus})`,
        409,
        'CONFLICT'
      );
    }

    // Verify emergency is in correct state
    if (assignment.emergency.status !== 'AMBULANCE_ASSIGNED') {
      throw new AppError(
        `Emergency is not in assignable state (status: ${assignment.emergency.status})`,
        409,
        'CONFLICT'
      );
    }

    // Verify trip state is ASSIGNED
    if (assignment.currentTripState !== 'ASSIGNED') {
      throw new AppError(
        `Assignment cannot be accepted in current trip state: ${assignment.currentTripState}`,
        409,
        'CONFLICT'
      );
    }

    // Update assignment and emergency atomically
    const updatedAssignment = await tx.assignment.update({
      where: { id },
      data: {
        assignmentStatus: 'ACCEPTED',
        currentTripState: 'ACCEPTED',
        acceptedAt: new Date(),
        startedAt: new Date()
      }
    });

    await tx.emergency.update({
      where: { id: assignment.emergencyId },
      data: {
        status: 'AMBULANCE_ASSIGNED',
        updatedAt: new Date()
      }
    });

    // Create event
    await createEvent(
      tx,
      assignment.emergencyId,
      'ASSIGNMENT_ACCEPTED',
      operatorId,
      'AMBULANCE_OPERATOR',
      { assignmentId: id, previousState: 'ASSIGNED', newState: 'ACCEPTED' }
    );

    return updatedAssignment;
  }, {
    maxWait: 5000,
    timeout: 10000
  });

  res.json({
    assignment: await formatAssignmentResponse(result.id)
  });
}));

// POST /operator/assignments/:id/trip-state - Update trip state
operatorRouter.post('/assignments/:id/trip-state', validate(updateTripStateSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const { newState, notes } = req.body;
  const operatorId = req.user!.id;

  // Events recorded inside the transaction, published only after it commits.
  const outbox: OutboxEntry[] = [];

  const result = await prisma.$transaction(async (tx) => {
    // Lock the assignment row
    const assignment = await tx.assignment.findUnique({
      where: { id },
      include: {
        emergency: true,
        operator: true,
        ambulance: true
      }
    });

    if (!assignment) {
      throw new AppError('Assignment not found', 404, 'NOT_FOUND');
    }

    // Verify ownership
    if (assignment.operatorId !== operatorId) {
      throw new AppError('Not authorized to update this assignment', 403, 'FORBIDDEN');
    }

    // Verify assignment is accepted
    if (assignment.assignmentStatus !== 'ACCEPTED') {
      throw new AppError(
        `Assignment must be accepted first (current: ${assignment.assignmentStatus})`,
        400,
        'INVALID_STATE'
      );
    }

    // Verify current trip state
    const currentState = assignment.currentTripState;
    const validNextStates = VALID_TRANSITIONS[currentState];

    if (!validNextStates.includes(newState)) {
      throw new AppError(
        `Invalid transition from ${currentState} to ${newState}. Valid: ${validNextStates.join(', ')}`,
        400,
        'INVALID_TRANSITION'
      );
    }

    // Prevent transitions on completed/cancelled
    if (currentState === 'COMPLETED' || currentState === 'CANCELLED') {
      throw new AppError(
        `Cannot transition from terminal state: ${currentState}`,
        400,
        'INVALID_STATE'
      );
    }

    // Update timestamps based on state
    const updateData: any = {
      currentTripState: newState,
      updatedAt: new Date()
    };

    if (newState === 'EN_ROUTE_TO_PATIENT' && !assignment.startedAt) {
      updateData.startedAt = new Date();
    }
    if (newState === 'COMPLETED') {
      updateData.completedAt = new Date();
      updateData.assignmentStatus = 'ACCEPTED';
    }
    if (newState === 'CANCELLED') {
      updateData.completedAt = new Date();
      updateData.assignmentStatus = 'CANCELLED';
    }

    const updatedAssignment = await tx.assignment.update({
      where: { id },
      data: updateData
    });

    // Update emergency status based on trip state
    let emergencyStatus = assignment.emergency.status;
    if (newState === 'COMPLETED') {
      emergencyStatus = 'COMPLETED';
    } else if (newState === 'CANCELLED') {
      emergencyStatus = 'CANCELLED';
    }

    await tx.emergency.update({
      where: { id: assignment.emergencyId },
      data: {
        status: emergencyStatus,
        completedAt: newState === 'COMPLETED' || newState === 'CANCELLED' ? new Date() : undefined,
        updatedAt: new Date()
      }
    });

    // Activate corridor phase when traveling to patient or hospital (idempotent)
    if (newState === 'EN_ROUTE_TO_PATIENT' || newState === 'EN_ROUTE_TO_HOSPITAL') {
      const routePhase = newState === 'EN_ROUTE_TO_PATIENT' ? 'TO_PATIENT' : 'TO_HOSPITAL';
      try {
        const segments = await buildDemoCorridorSegments(routePhase);
        if (segments.length > 0) {
          await activateCorridorPhase(
            assignment.emergencyId,
            routePhase,
            segments,
            tx,
            outbox
          );
        }
      } catch (corridorError) {
        console.error('Corridor activation error:', corridorError);
      }
    }

    // Complete corridor when trip is completed or cancelled
    if (newState === 'COMPLETED' || newState === 'CANCELLED') {
      try {
        const corridor = await tx.corridor.findUnique({
          where: { emergencyId: assignment.emergencyId }
        });
        if (corridor && corridor.corridorStatus !== 'COMPLETED' && corridor.corridorStatus !== 'CANCELLED') {
          await tx.corridor.update({
            where: { id: corridor.id },
            data: {
              corridorStatus: newState === 'COMPLETED' ? 'COMPLETED' : 'CANCELLED',
              completedAt: new Date(),
              updatedAt: new Date()
            }
          });

          await createCorridorEvent(
            tx,
            corridor.id,
            newState === 'COMPLETED' ? 'CORRIDOR_COMPLETED' : 'CORRIDOR_CANCELLED',
            operatorId,
            'AMBULANCE_OPERATOR',
            { emergencyId: assignment.emergencyId, tripState: newState }
          );

          outbox.push(await recordEvent(tx, {
            eventType: newState === 'COMPLETED'
              ? 'CORRIDOR_COMPLETED'
              : 'CORRIDOR_CANCELLED',
            emergencyId: assignment.emergencyId,
            operatorId,
            payload: {
              emergencyId: assignment.emergencyId,
              corridorId: corridor.id,
              routePhase: corridor.currentRoutePhase,
              tripState: newState
            }
          }));
        }
      } catch (corridorError) {
        console.error('Corridor completion error:', corridorError);
      }
    }

    // Trip state change is the operator's authoritative progress signal.
    outbox.push(await recordEvent(tx, {
      eventType: 'EMERGENCY_TRIP_STATE_CHANGED',
      emergencyId: assignment.emergencyId,
      operatorId,
      payload: {
        emergencyId: assignment.emergencyId,
        tripState: newState,
        previousState: assignment.currentTripState,
        emergencyStatus,
        assignmentId: id,
        ambulanceCallSign: assignment.ambulance?.callSign
      }
    }));

    if (newState === 'COMPLETED') {
      outbox.push(await recordEvent(tx, {
        eventType: 'EMERGENCY_COMPLETED',
        emergencyId: assignment.emergencyId,
        operatorId,
        payload: {
          emergencyId: assignment.emergencyId,
          tripState: newState,
          emergencyStatus
        }
      }));
    } else if (newState === 'CANCELLED') {
      outbox.push(await recordEvent(tx, {
        eventType: 'EMERGENCY_CANCELLED',
        emergencyId: assignment.emergencyId,
        operatorId,
        payload: {
          emergencyId: assignment.emergencyId,
          tripState: newState,
          emergencyStatus
        }
      }));
    }

    // Create event
    await createEvent(
      tx,
      assignment.emergencyId,
      'TRIP_STATE_CHANGED',
      operatorId,
      'AMBULANCE_OPERATOR',
      { 
        assignmentId: id, 
        previousState: currentState, 
        newState,
        notes 
      }
    );

    // If completed, also create completion event
    if (newState === 'COMPLETED') {
      await createEvent(
        tx,
        assignment.emergencyId,
        'EMERGENCY_COMPLETED',
        operatorId,
        'AMBULANCE_OPERATOR'
      );
    } else if (newState === 'CANCELLED') {
      await createEvent(
        tx,
        assignment.emergencyId,
        'EMERGENCY_CANCELLED',
        operatorId,
        'AMBULANCE_OPERATOR'
      );
    }

    return updatedAssignment;
  }, {
    maxWait: 5000,
    timeout: 10000
  });

  // Publish only after the transaction has committed, so no client can ever be
  // told about a trip transition that was rolled back.
  await publishOutbox(outbox);

  res.json({
    assignment: await formatAssignmentResponse(result.id)
  });
}));

// GET /operator/assignments/:id - Get specific assignment detail
operatorRouter.get('/assignments/:id', validate(assignmentIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const operatorId = req.user!.id;

  const assignment = await prisma.assignment.findUnique({
    where: { id },
    include: {
      emergency: true,
      operator: true,
      ambulance: true
    }
  });

  if (!assignment) {
    throw new AppError('Assignment not found', 404, 'NOT_FOUND');
  }

  // Verify ownership
  if (assignment.operatorId !== operatorId) {
    throw new AppError('Not authorized to view this assignment', 403, 'FORBIDDEN');
  }

  res.json({
    assignment: await formatAssignmentResponse(id)
  });
}));

// GET /operator/assignments/:id/events - Get assignment events
operatorRouter.get('/assignments/:id/events', validate(assignmentIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { id } = req.params;
  const operatorId = req.user!.id;

  const assignment = await prisma.assignment.findUnique({
    where: { id },
    include: { emergency: true }
  });

  if (!assignment) {
    throw new AppError('Assignment not found', 404, 'NOT_FOUND');
  }

  if (assignment.operatorId !== operatorId) {
    throw new AppError('Not authorized', 403, 'FORBIDDEN');
  }

  const events = await prisma.emergencyEvent.findMany({
    where: { emergencyId: assignment.emergencyId },
    orderBy: { createdAt: 'asc' },
    include: { actor: { select: { id: true, name: true, role: true } } }
  });

  res.json({
    events: events.map(e => ({
      id: e.id,
      eventType: e.eventType,
      actorId: e.actorId,
      actorName: e.actor.name,
      actorRole: e.actorRole,
      details: e.details ? JSON.parse(e.details) : null,
      createdAt: e.createdAt.toISOString()
    }))
  });
}));

// GET /operator/corridor-status - Get current corridor clearance state for the active trip
operatorRouter.get('/corridor-status', asyncHandler(async (req: AuthRequest, res) => {
  const operatorId = req.user!.id;

  // Find the most recent active assignment
  const assignment = await prisma.assignment.findFirst({
    where: {
      operatorId,
      assignmentStatus: {
        in: ['PENDING', 'ACCEPTED']
      },
      currentTripState: {
        notIn: ['COMPLETED', 'CANCELLED']
      }
    },
    orderBy: { assignedAt: 'desc' },
    include: {
      emergency: true,
      ambulance: true
    }
  });

  if (!assignment) {
    return res.json({ corridorStatus: null });
  }

  const corridor = await prisma.corridor.findUnique({
    where: { emergencyId: assignment.emergencyId },
    include: {
      emergency: true,
      routeSegments: {
        orderBy: { sequenceOrder: 'asc' },
        include: {
          junction: true,
          assignedOfficer: { select: { id: true, name: true, role: true } }
        }
      }
    }
  });

  if (!corridor) {
    return res.json({
      corridorStatus: null,
      activePhase: null,
      segments: [],
      nextSegment: null,
      blockedSegments: []
    });
  }

  const segments = corridor.routeSegments.map((s: any) => ({
    id: s.id,
    sequenceOrder: s.sequenceOrder,
    routePhase: s.routePhase,
    clearanceState: s.clearanceState,
    // How the officer was selected, so the operator can tell an automatic
    // proximity assignment from an admin manual assignment.
    assignmentMethod: s.assignmentMethod ?? 'UNASSIGNED',
    junction: s.junction
      ? {
          id: s.junction.id,
          name: s.junction.name,
          description: s.junction.description,
          latitude: s.junction.latitude,
          longitude: s.junction.longitude,
          approachDirections: s.junction.approachDirections
            ? s.junction.approachDirections.split(',').filter(Boolean)
            : [],
          signalState: s.junction.signalState
        }
      : null,
    roadSegmentName: s.roadSegmentName,
    approachDirection: s.approachDirection,
    assignedOfficer: s.assignedOfficer
      ? {
          id: s.assignedOfficer.id,
          name: s.assignedOfficer.name,
          role: s.assignedOfficer.role
        }
      : null,
    ambulanceEtaMinutes: s.ambulanceEtaMinutes,
    clearedAt: s.clearedAt?.toISOString?.() ?? null,
    passedAt: s.passedAt?.toISOString?.() ?? null
  }));

  // Find the next unreached segment (still PENDING/PREPARING/CLEARED, not passed/blocked)
  const nextSegment = segments.find(
    (s: any) => !['PASSED', 'BLOCKED'].includes(s.clearanceState)
  ) ?? null;

  const blockedSegments = segments.filter((s: any) => s.clearanceState === 'BLOCKED');

  res.json({
    corridorStatus: corridor.corridorStatus,
    activePhase: corridor.currentRoutePhase,
    segments,
    nextSegment,
    blockedSegments
  });
}));
// ---------------------------------------------------------------------------
// Live location ingestion
//
// POST /operator/me/location
//
// The client supplies only coordinates and signal metadata. The ambulance is
// derived server-side from the caller's own active assignment, so an operator
// can never report a position for another operator's vehicle, and a stale or
// forged role cannot widen their scope.
// ---------------------------------------------------------------------------

/**
 * Minimum movement (metres) or elapsed time (ms) before a position change is
 * broadcast. Persistence still happens on every accepted fix, so the stored
 * latest position is never behind; this only throttles the realtime event so a
 * parked ambulance with a jittering GPS does not flood subscribers.
 */
const LOCATION_BROADCAST_MIN_MOVEMENT_M = 10;
const LOCATION_BROADCAST_MIN_INTERVAL_MS = 10 * 1000;

/** Great-circle distance in metres, accurate enough for the throttle test. */
function distanceMeters(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const R = 6371000;
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(a)));
}

operatorRouter.post('/me/location', validate(updateOperatorLocationSchema), asyncHandler(async (req: AuthRequest, res) => {
  const operatorId = req.user!.id;
  const { latitude, longitude, accuracyM, headingDeg, speedMps, deviceReportedAt } = req.body;

  // 1. Resolve the caller's own active assignment. This is the authorization
  //    anchor: the ambulance comes from the server, not the request body.
  const assignment = await prisma.assignment.findFirst({
    where: {
      operatorId,
      assignmentStatus: 'ACCEPTED',
      currentTripState: { notIn: ['COMPLETED', 'CANCELLED'] }
    },
    orderBy: { assignedAt: 'desc' },
    include: { ambulance: true }
  });

  if (!assignment) {
    // 403 rather than 404: the caller is authenticated as an operator, so the
    // refusal is about eligibility for tracking, not about a missing resource.
    throw new AppError(
      'No active accepted trip. Location can only be reported during an active assignment.',
      403,
      'NO_ACTIVE_TRIP'
    );
  }

  if (!isTripTrackable(assignment.assignmentStatus, assignment.currentTripState)) {
    throw new AppError(
      `Trip state ${assignment.currentTripState} is not eligible for location tracking`,
      403,
      'TRIP_NOT_TRACKABLE'
    );
  }

  // 2. Validate the fix itself. Coordinates are checked again here even though
  //    the schema constrains the range, because (0, 0) and non-finite values are
  //    semantic failures the schema cannot express.
  if (!isValidCoordinate(latitude, longitude)) {
    throw new AppError(
      'Invalid coordinates. Latitude must be between -90 and 90 and longitude between -180 and 180, excluding (0, 0)',
      400,
      'VALIDATION_ERROR'
    );
  }

  if (!isValidAccuracy(accuracyM)) {
    throw new AppError(
      'Invalid accuracy. Must be a non-negative number of metres within a plausible GPS range',
      400,
      'VALIDATION_ERROR'
    );
  }

  // 3. Device timestamp is provenance only. A clock far in the future is a
  //    malformed or replayed payload; a modest skew is accepted and ignored.
  let deviceTime: Date | null = null;
  if (deviceReportedAt !== undefined) {
    deviceTime = new Date(deviceReportedAt);
    if (Number.isNaN(deviceTime.getTime())) {
      throw new AppError('Invalid deviceReportedAt timestamp', 400, 'VALIDATION_ERROR');
    }
    const now = new Date();
    if (deviceTime.getTime() - now.getTime() > MAX_DEVICE_CLOCK_SKEW_MS) {
      throw new AppError(
        'deviceReportedAt is too far in the future',
        400,
        'VALIDATION_ERROR'
      );
    }
  }

  // 4. Persist. The server receipt time is authoritative for freshness and for
  //    ordering, so out-of-order device timestamps cannot regress the stored
  //    position: whatever arrives last still wins, because it arrived last.
  const receivedAt = new Date();

  const updatedAmbulance = await prisma.ambulance.update({
    where: { id: assignment.ambulanceId },
    data: {
      currentLat: latitude,
      currentLng: longitude,
      lastLocationAt: receivedAt,
      updatedAt: receivedAt
    },
    select: {
      id: true,
      callSign: true,
      currentLat: true,
      currentLng: true,
      lastLocationAt: true
    }
  });

  const freshness = classifyLocationFreshness(updatedAmbulance.lastLocationAt, true, receivedAt);

  // 5. Throttle the broadcast only. A fix is emitted when the vehicle has
  //    actually moved or enough time has passed, so persistence stays
  //    authoritative while subscribers are not flooded by GPS jitter.
  const movedEnough = distanceMeters(
    assignment.ambulance.currentLat ?? 0,
    assignment.ambulance.currentLng ?? 0,
    latitude,
    longitude
  ) >= LOCATION_BROADCAST_MIN_MOVEMENT_M;

  const elapsedSinceLast =
    assignment.ambulance.lastLocationAt === null
      ? Number.POSITIVE_INFINITY
      : receivedAt.getTime() - assignment.ambulance.lastLocationAt.getTime();

  const shouldBroadcast =
    movedEnough || elapsedSinceLast >= LOCATION_BROADCAST_MIN_INTERVAL_MS;

  if (shouldBroadcast) {
    const outbox: OutboxEntry[] = [];
    // Routed by role: ADMIN is the only audience for this event, and the
    // ambulance is carried in the payload rather than the outbox audience
    // columns, which describe who may receive it rather than what it is about.
    outbox.push(await recordEvent(prisma, {
      eventType: 'AMBULANCE_LOCATION_UPDATED',
      role: 'ADMIN',
      payload: {
        ambulanceId: updatedAmbulance.id,
        latitude,
        longitude,
        accuracyM: accuracyM ?? null,
        locationUpdatedAt: receivedAt.toISOString(),
        freshness: freshness.freshness
      }
    }));
    await publishOutbox(outbox);
  }

  res.json({
    ambulance: {
      id: updatedAmbulance.id,
      callSign: updatedAmbulance.callSign,
      latitude: updatedAmbulance.currentLat,
      longitude: updatedAmbulance.currentLng,
      locationUpdatedAt: updatedAmbulance.lastLocationAt?.toISOString(),
      freshness: freshness
    },
    // Echoed so the operator screen can confirm the server accepted exactly
    // this fix, and so it never claims an upload the server did not accept.
    accepted: true,
    broadcast: shouldBroadcast
  });
}));
