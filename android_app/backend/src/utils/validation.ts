import { z } from 'zod';

// ============================================================================
// Auth schemas
// ============================================================================

export const loginSchema = z.object({
  body: z.object({
    phone: z.string().optional(),
    email: z.string().email('Invalid email format').optional(),
    password: z.string().min(6, 'Password must be at least 6 characters'),
  }).refine(
    (body) => body.email !== undefined || body.phone !== undefined,
    { message: 'Either email or phone is required', path: ['body'] }
  ),
});

export const registerSchema = z.object({
  body: z.object({
    email: z.string().email('Invalid email format'),
    password: z.string().min(6, 'Password must be at least 6 characters'),
    name: z.string().min(1, 'Name is required').max(100),
    phone: z.string().nullish(),
  }),
});

export const refreshTokenSchema = z.object({
  body: z.object({
    refreshToken: z.string().min(1, 'Refresh token required'),
  }),
});

// ============================================================================
// Admin schemas
// ============================================================================

export const adminLocationSnapshotSchema = z.object({
  query: z.object({
    freshness: z.enum(['LIVE', 'STALE', 'UNAVAILABLE']).optional(),
  }),
});

export const adminEmergencyListSchema = z.object({
  query: z.object({
    status: z.string().optional(),
    priority: z.enum(['P1', 'P2', 'P3']).optional(),
    type: z.string().optional(),
    search: z.string().optional(),
    limit: z.string().optional(),
    offset: z.string().optional(),
  }),
});

export const adminEmergencyIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const adminCancelEmergencySchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    reason: z.string().min(1, 'Reason required'),
  }),
});

export const adminUserIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const adminUpdateUserSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    role: z.enum(['PATIENT', 'AMBULANCE_OPERATOR', 'AMBULANCE_PROVIDER', 'TRAFFIC_POLICE', 'ADMIN']).optional(),
    isActive: z.boolean().optional(),
  }),
});

export const adminUserListSchema = z.object({
  query: z.object({
    role: z.string().optional(),
    isActive: z.string().optional(),
    search: z.string().optional(),
  }),
});

export const adminCreateUserSchema = z.object({
  body: z.object({
    email: z.string().email(),
    password: z.string().min(6),
    name: z.string().min(1),
    phone: z.string().optional(),
    role: z.enum(['AMBULANCE_OPERATOR', 'AMBULANCE_PROVIDER', 'TRAFFIC_POLICE', 'ADMIN']),
  }),
});

export const adminAuditLogListSchema = z.object({
  query: z.object({
    action: z.string().optional(),
    targetType: z.string().optional(),
    actorId: z.string().optional(),
    limit: z.string().optional(),
    offset: z.string().optional(),
  }),
});

export const ADMIN_ASSIGNABLE_ROLES = ['AMBULANCE_OPERATOR', 'AMBULANCE_PROVIDER', 'TRAFFIC_POLICE', 'ADMIN'] as const;

// ============================================================================
// Common / Emergency schemas
// ============================================================================

export const emergencyIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const createEmergencySchema = z.object({
  body: z.object({
    type: z.string().min(1),
    assessment: z.record(z.any()),
    location: z.object({
      latitude: z.number().gte(-90).lte(90),
      longitude: z.number().gte(-180).lte(180),
    }),
    patientPhone: z.string().optional(),
    callerPhone: z.string().optional(),
    notes: z.string().optional(),
  }),
});

// ============================================================================
// Operator schemas
// ============================================================================

export const assignmentIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const updateTripStateSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    newState: z.enum(['ASSIGNED', 'ACCEPTED', 'EN_ROUTE_TO_PATIENT', 'PATIENT_REACHED', 'PATIENT_ONBOARD', 'EN_ROUTE_TO_HOSPITAL', 'ARRIVED_AT_HOSPITAL', 'COMPLETED', 'CANCELLED']),
    notes: z.string().optional(),
  }),
});

export const acceptAssignmentSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const updateOperatorLocationSchema = z.object({
  body: z.object({
    latitude: z.number().gte(-90).lte(90),
    longitude: z.number().gte(-180).lte(180),
    accuracyM: z.number().min(0).optional(),
    headingDeg: z.number().optional(),
    speedMps: z.number().optional(),
    deviceReportedAt: z.number().optional(),
  }),
});

// ============================================================================
// Traffic schemas
// ============================================================================

export const clearanceTaskIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const updateClearanceTaskSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    newState: z.enum(['PREPARING', 'CLEARED', 'BLOCKED', 'PASSED', 'CANCELLED']),
    blockageReason: z.enum(['ROAD_BLOCKED', 'ACCIDENT_AHEAD', 'HEAVY_CONGESTION', 'EMERGENCY_VEHICLE_OBSTRUCTION', 'UNSAFE_CONDITIONS', 'OTHER']).optional(),
    blockageNotes: z.string().max(500).optional(),
  }),
});

export const junctionIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const createJunctionSchema = z.object({
  body: z.object({
    name: z.string().min(1, 'Name required').max(100),
    description: z.string().max(500).optional(),
    latitude: z.number().gte(-90).lte(90),
    longitude: z.number().gte(-180).lte(180),
    approachDirections: z.array(z.string()).optional(),
    signalState: z.enum(['GREEN', 'YELLOW', 'RED', 'UNKNOWN']).optional(),
    isActive: z.boolean().optional(),
  }),
});

export const updateJunctionSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    name: z.string().min(1).max(100).optional(),
    description: z.string().max(500).optional(),
    latitude: z.number().gte(-90).lte(90).optional(),
    longitude: z.number().gte(-180).lte(180).optional(),
    approachDirections: z.array(z.string()).optional(),
    signalState: z.enum(['GREEN', 'YELLOW', 'RED', 'UNKNOWN']).optional(),
    isActive: z.boolean().optional(),
  }),
});

export const corridorIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const createCorridorSchema = z.object({
  body: z.object({
    emergencyId: z.string().uuid(),
    routePhase: z.string().min(1).max(100),
    segments: z.array(z.object({
      sequenceOrder: z.number().int(),
      junctionId: z.string().uuid().optional(),
      name: z.string().max(100).optional(),
      approachDirection: z.string().max(50).optional(),
      ambulanceEtaMinutes: z.number().int().min(0).optional(),
      assignedOfficerId: z.string().uuid().optional(),
      assignmentMethod: z.enum(['AUTO', 'MANUAL']).optional(),
    })),
  }),
});

export const updateCorridorSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    currentRoutePhase: z.string().max(100).optional(),
    corridorStatus: z.enum(['ACTIVE', 'COMPLETED', 'CANCELLED']).optional(),
    routeChangeReason: z.string().max(500).optional(),
  }),
});

// Location and duty status updates
export const updateMyLocationSchema = z.object({
  body: z.object({
    latitude: z.number().gte(-90).lte(90),
    longitude: z.number().gte(-180).lte(180),
    accuracyM: z.number().min(0).optional(),
    dutyStatus: z.enum(['ACTIVE', 'OFF_DUTY', 'ON_CALL', 'ON_DUTY']).optional(),
  }),
});

export const updateMyDutyStatusSchema = z.object({
  body: z.object({
    dutyStatus: z.enum(['ACTIVE', 'OFF_DUTY', 'ON_CALL', 'ON_DUTY']),
  }),
});

export const manualAssignTaskSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    officerId: z.string().uuid(),
    reason: z.string().max(500),
  }),
});

// ============================================================================
// Provider schemas
// ============================================================================

export const createAmbulanceSchema = z.object({
  body: z.object({
    callSign: z.string().min(1).max(20),
    type: z.enum(['ALS', 'BLS', 'ICC', 'STARLIFE']),
    providerName: z.string().optional(),
    currentLat: z.number().gte(-90).lte(90).optional(),
    currentLng: z.number().gte(-180).lte(180).optional(),
    capabilities: z.array(z.string()).optional(),
    status: z.enum(['AVAILABLE', 'EN_ROUTE', 'IN_SERVICE', 'OUT_OF_SERVICE']).optional(),
  }),
});

export const updateAmbulanceSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    callSign: z.string().min(1).max(20).optional(),
    type: z.enum(['ALS', 'BLS', 'ICC', 'STARLIFE']).optional(),
    providerName: z.string().optional(),
    currentLat: z.number().gte(-90).lte(90).optional(),
    currentLng: z.number().gte(-180).lte(180).optional(),
    capabilities: z.array(z.string()).optional(),
    status: z.enum(['AVAILABLE', 'EN_ROUTE', 'IN_SERVICE', 'OUT_OF_SERVICE']).optional(),
    isActive: z.boolean().optional(),
  }),
});

export const ambulanceIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const ambulanceIdParamSchema = z.object({
  params: z.object({
    ambulanceId: z.string().uuid(),
  }),
});

export const createEquipmentSchema = z.object({
  body: z.object({
    name: z.string().min(1).max(100),
    type: z.enum(['LIFE_SUPPORT', 'MONITORING', 'MEDICAL', 'OTHER']),
    manufacturer: z.string().max(100).optional(),
    model: z.string().max(100).optional(),
    serialNumber: z.string().max(100).optional(),
    status: z.enum(['OPERATIONAL', 'MAINTENANCE', 'OUT_OF_SERVICE']).optional(),
    isMandatory: z.boolean().optional(),
    expiryDate: z.string().datetime().optional(),
    quantity: z.number().int().min(1).optional(),
    category: z.string().optional(),
    isFunctional: z.boolean().optional(),
  }),
});

export const updateEquipmentSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    name: z.string().min(1).max(100).optional(),
    type: z.enum(['LIFE_SUPPORT', 'MONITORING', 'MEDICAL', 'OTHER']).optional(),
    manufacturer: z.string().max(100).optional(),
    model: z.string().max(100).optional(),
    serialNumber: z.string().max(100).optional(),
    status: z.enum(['OPERATIONAL', 'MAINTENANCE', 'OUT_OF_SERVICE']).optional(),
    isMandatory: z.boolean().optional(),
    expiryDate: z.string().datetime().optional(),
    quantity: z.number().int().min(1).optional(),
    category: z.string().optional(),
    isFunctional: z.boolean().optional(),
  }),
});

export const equipmentIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});

export const assignOperatorToAmbulanceSchema = z.object({
  params: z.object({
    ambulanceId: z.string().uuid(),
  }),
  body: z.object({
    operatorId: z.string().uuid(),
    assignmentType: z.enum(['DRIVER', 'PARAMEDIC', 'ASSISTANT']),
  }),
});

export const removeOperatorFromAmbulanceSchema = z.object({
  params: z.object({
    ambulanceId: z.string().uuid(),
  }),
  body: z.object({
    operatorId: z.string().uuid(),
  }),
});

// ============================================================================
// Inspection schemas
// ============================================================================

export const createInspectionSchema = z.object({
  params: z.object({
    ambulanceId: z.string().uuid(),
  }),
  body: z.object({
    outcome: z.enum(['PASS', 'FAIL', 'CONDITIONAL_PASS']),
    checklistItems: z.record(z.any()).optional(),
    mandatoryEquipmentChecks: z.record(z.any()).optional(),
    documentChecks: z.record(z.any()).optional(),
    failedItems: z.array(z.string()).optional(),
    notes: z.string().optional(),
    validUntil: z.string().datetime().optional(),
  }),
});

export const updateInspectionSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
  body: z.object({
    outcome: z.enum(['PASS', 'FAIL', 'CONDITIONAL_PASS']).optional(),
    checklistItems: z.record(z.any()).optional(),
    mandatoryEquipmentChecks: z.record(z.any()).optional(),
    documentChecks: z.record(z.any()).optional(),
    failedItems: z.array(z.string()).optional(),
    notes: z.string().optional(),
    validUntil: z.string().datetime().optional(),
  }),
});

export const inspectionIdSchema = z.object({
  params: z.object({
    id: z.string().uuid(),
  }),
});