// Canonical set of realtime event type names.
//
// Kept separate from the TypeScript union so both the runtime validation and the
// Flutter-side catalog can reference one source of truth.

export const REALTIME_EVENT_TYPES: ReadonlySet<string> = new Set([
  // Emergency lifecycle
  'EMERGENCY_CREATED',
  'EMERGENCY_PRIORITY_CHANGED',
  'EMERGENCY_AMBULANCE_ASSIGNED',
  'EMERGENCY_OPERATOR_ACCEPTED',
  'EMERGENCY_TRIP_STATE_CHANGED',
  'EMERGENCY_COMPLETED',
  'EMERGENCY_CANCELLED',
  // Clearance task lifecycle
  'CLEARANCE_TASK_CREATED',
  'CLEARANCE_TASK_ASSIGNED',
  'CLEARANCE_TASK_REASSIGNED',
  'CLEARANCE_TASK_CANCELLED',
  'CLEARANCE_TASK_STATE_CHANGED',
  'JUNCTION_PREPARING',
  'JUNCTION_CLEARED',
  'JUNCTION_PASSED',
  'SEGMENT_BLOCKED',
  'BLOCKAGE_RESOLVED',
  // Corridor lifecycle
  'CORRIDOR_PHASE_ACTIVATED',
  'CORRIDOR_COMPLETED',
  'CORRIDOR_CANCELLED',
  // Location, assignment and recovery
  'OFFICER_LOCATION_ACCEPTED',
  // Operator-reported live ambulance position. ADMIN-scoped only.
  'AMBULANCE_LOCATION_UPDATED',
  'ASSIGNMENT_REEVALUATION_COMPLETED',
  'TASK_REMAINS_UNASSIGNED'
]);
