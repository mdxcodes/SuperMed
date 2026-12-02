// Centralized real-time event catalog.
//
// The backend and Flutter clients both reference these type names and payload
// shapes. Payloads intentionally carry identifiers plus only the fields a client
// needs to decide whether to refetch authoritative state - never whole records,
// and never patient medical information to Traffic Police.

export const EVENT_SCHEMA_VERSION = 1;

export type RealtimeEventType =
  // Emergency lifecycle
  | 'EMERGENCY_CREATED'
  | 'EMERGENCY_PRIORITY_CHANGED'
  | 'EMERGENCY_AMBULANCE_ASSIGNED'
  | 'EMERGENCY_OPERATOR_ACCEPTED'
  | 'EMERGENCY_TRIP_STATE_CHANGED'
  | 'EMERGENCY_COMPLETED'
  | 'EMERGENCY_CANCELLED'
  // Clearance task lifecycle
  | 'CLEARANCE_TASK_CREATED'
  | 'CLEARANCE_TASK_ASSIGNED'
  | 'CLEARANCE_TASK_REASSIGNED'
  | 'CLEARANCE_TASK_CANCELLED'
  | 'CLEARANCE_TASK_STATE_CHANGED'
  | 'JUNCTION_PREPARING'
  | 'JUNCTION_CLEARED'
  | 'JUNCTION_PASSED'
  | 'SEGMENT_BLOCKED'
  | 'BLOCKAGE_RESOLVED'
  // Corridor lifecycle
  | 'CORRIDOR_PHASE_ACTIVATED'
  | 'CORRIDOR_COMPLETED'
  | 'CORRIDOR_CANCELLED'
  // Location, assignment and recovery
  | 'OFFICER_LOCATION_ACCEPTED'
  // Operator-reported live ambulance position. ADMIN-scoped only.
  | 'AMBULANCE_LOCATION_UPDATED'
  | 'ASSIGNMENT_REEVALUATION_COMPLETED'
  | 'TASK_REMAINS_UNASSIGNED'
  | 'EMERGENCY_UPDATED';

/** Events a client can act on without a refetch. */
export const STATE_CHANGING_EVENTS: ReadonlySet<RealtimeEventType> = new Set([
  'JUNCTION_PREPARING',
  'JUNCTION_CLEARED',
  'JUNCTION_PASSED',
  'SEGMENT_BLOCKED',
  'BLOCKAGE_RESOLVED'
]);

export interface RealtimeEventEnvelope {
  /** Stable event ID. Clients deduplicate on this. */
  eventId: string;
  eventType: RealtimeEventType;
  schemaVersion: number;
  /** ISO-8601 occurrence time (server generated). */
  occurredAt: string;
  /** Monotonic per-database cursor for gap-free replay. */
  seq: number;
  /** Minimal payload - see RealtimeEventPayload. */
  payload: RealtimeEventPayload;
}

export interface RealtimeEventPayload {
  emergencyId?: string;
  officerId?: string;
  operatorId?: string;
  clearanceTaskId?: string;
  routeSegmentId?: string;
  corridorId?: string;
  /** Assignment the operator is acting on, when the event is trip-scoped. */
  assignmentId?: string;
  /** Ambulance call sign, when authorized for the receiving role. */
  ambulanceCallSign?: string;
  junctionId?: string | null;
  junctionName?: string | null;
  taskStatus?: string;
  clearanceState?: string;
  assignmentMethod?: string;
  previousState?: string;
  newState?: string;
  routePhase?: string;
  /** Number of segments in the corridor or phase being activated. */
  segmentCount?: number;
  /** Emergency status as seen by the patient/operator. */
  emergencyStatus?: string;
  /** Officer duty status at the time of a location/reassignment event. */
  dutyStatus?: string;
  tripState?: string;
  priority?: string;
  blockageReason?: string;
  blockageReasonLabel?: string;
  /** Officer-facing counts after a re-evaluation. */
  unassignedCount?: number;
  assignedCount?: number;
  /** Position of the segment within its ordered corridor. */
  sequenceNumber?: number;
  /** Present on TASK_REMAINS_UNASSIGNED and re-evaluation outcomes. */
  noCandidateReason?: string | null;
  /** Previous owner, set on reassignment events. */
  previousOfficerId?: string | null;
  /** Accuracy in metres of an accepted officer location. */
  accuracyM?: number | null;
  /** Ambulance the event concerns, for ADMIN-scoped location updates. */
  ambulanceId?: string | null;
  /** Accepted live position, only for events the receiving role may see. */
  latitude?: number | null;
  longitude?: number | null;
  heading?: number | null;
  speed?: number | null;
  /** Server receipt time of the accepted fix, authoritative for freshness. */
  locationUpdatedAt?: string | null;
  /** LIVE | STALE | UNAVAILABLE, classified by the server at ingest. */
  freshness?: string | null;
  /** Set when the payload carries no authoritative state and a refetch is required. */
  requiresRefetch?: boolean;
}

/** Delivery topic the server assigns a connection to. */
export type RealtimeScopeKind = 'OFFICER' | 'OPERATOR' | 'PATIENT';

/** Client -> server control messages over the WebSocket. */
export type ClientMessage =
  | { type: 'AUTH'; token: string; scopes: string[] }
  | { type: 'SUBSCRIBE'; scopes: string[]; cursor?: number | null }
  | { type: 'SUBSCRIBE_EMERGENCY'; emergencyId: string }
  | { type: 'UNSUBSCRIBE_EMERGENCY'; emergencyId: string }
  | { type: 'LOCATION_UPDATE'; ambulanceId: string; emergencyId: string; lat: number; lng: number; heading: number; speed: number }
  | { type: 'PING' }
  | { type: 'LOGOUT' };

/** Server -> client control messages. */
export type ServerMessage =
  | { type: 'AUTH_OK'; role: string; cursor: number }
  | { type: 'AUTH_FAILED'; reason: 'TOKEN_INVALID' | 'USER_INACTIVE' }
  | { type: 'SUBSCRIBED'; scopes: string[]; cursor: number }
  | { type: 'SUBSCRIBED_EMERGENCY'; emergencyId: string; snapshot: { ambulanceLocation: any; routeSegments: any[] } }
  | { type: 'UNSUBSCRIBED_EMERGENCY'; emergencyId: string }
  | { type: 'EVENT'; event: RealtimeEventEnvelope }
  | { type: 'EVENTS'; events: RealtimeEventEnvelope[] }
  | { type: 'PONG'; timestamp: string }
  | { type: 'ERROR'; code: string; message: string }
  | { type: 'CLOSING'; reason: string }
  | { type: 'LOCATION_UPDATE_ACK'; ambulanceId: string; emergencyId: string; lat: number; lng: number; heading: number; speed: number };

export interface EmitEventInput {
  eventType: RealtimeEventType;
  payload: RealtimeEventPayload;
  /** Explicit recipients. Exactly one of officerId / emergencyId / role is expected. */
  officerId?: string | null;
  emergencyId?: string | null;
  operatorId?: string | null;
  role?: string | null;
}
