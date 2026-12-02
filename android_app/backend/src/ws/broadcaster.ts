import { realtimeBus } from '../realtime/eventBus.js';
import type { RealtimeEventEnvelope, RealtimeEventType } from '../realtime/eventCatalog.js';

// Message types expected by the Flutter client for AMBULANCE_LOCATION_UPDATED
export type LocationUpdateMessage = {
  type: 'AMBULANCE_LOCATION_UPDATED';
  ambulanceId: string;
  emergencyId: string;
  lat: number;
  lng: number;
  heading: number;
  speed: number;
  timestamp: string;
};

// Message types for segment status changes
export type SegmentStatusChangedMessage = {
  type: 'SEGMENT_STATUS_CHANGED';
  emergencyId: string;
  segmentId: string;
  sequenceOrder: number;
  status: string;
  clearedByOfficerId?: string;
  updatedAt: string;
};

// Message types for emergency updates
export type EmergencyUpdatedMessage = {
  type: 'EMERGENCY_UPDATED';
  emergencyId: string;
  status: string;
  ambulanceId?: string;
  routePolyline?: string;
  routeSegments?: Array<{
    id: string;
    sequenceOrder: number;
    status: string;
    startLat: number;
    startLng: number;
    endLat: number;
    endLng: number;
  }>;
};

// Broadcast an ambulance location update via the realtime event bus
// This publishes directly to the realtime bus for WS delivery to authorized clients
export function broadcastAmbulanceLocationUpdate(
  ambulanceId: string,
  emergencyId: string,
  lat: number,
  lng: number,
  heading: number,
  speed: number,
  timestamp: string
): void {
  const envelope: RealtimeEventEnvelope = {
    eventId: crypto.randomUUID(),
    eventType: 'AMBULANCE_LOCATION_UPDATED' as RealtimeEventType,
    schemaVersion: 1,
    occurredAt: new Date().toISOString(),
    seq: 0,
    payload: {
      ambulanceId,
      emergencyId,
      latitude: lat,
      longitude: lng,
      heading,
      speed,
      locationUpdatedAt: timestamp,
      freshness: 'LIVE',
      requiresRefetch: false
    }
  };

  realtimeBus.emit('event', envelope);
  realtimeBus.emit('AMBULANCE_LOCATION_UPDATED', envelope);
}

// Broadcast a segment status change via the realtime event bus
export function broadcastSegmentStatusChanged(
  emergencyId: string,
  segmentId: string,
  sequenceOrder: number,
  status: string,
  clearedByOfficerId?: string
): void {
  const envelope: RealtimeEventEnvelope = {
    eventId: crypto.randomUUID(),
    eventType: 'SEGMENT_STATUS_CHANGED' as RealtimeEventType,
    schemaVersion: 1,
    occurredAt: new Date().toISOString(),
    seq: 0,
    payload: {
      emergencyId,
      clearanceState: status,
      ...(clearedByOfficerId ? { clearedByOfficerId } : {}),
      freshness: 'LIVE',
      requiresRefetch: false
    }
  };

  realtimeBus.emit('event', envelope);
  realtimeBus.emit('SEGMENT_STATUS_CHANGED', envelope);
}

// Broadcast an emergency updated event via the realtime event bus
export function broadcastEmergencyUpdated(
  emergencyId: string,
  status: string,
  ambulanceId?: string,
  routePolyline?: string,
  routeSegments?: Array<{
    id: string;
    sequenceOrder: number;
    status: string;
    startLat: number;
    startLng: number;
    endLat: number;
    endLng: number;
  }>
): void {
  const segmentsSummary = routeSegments?.map(seg => ({
    id: seg.id,
    sequenceOrder: seg.sequenceOrder,
    status: seg.status,
    startLat: seg.startLat,
    startLng: seg.startLng,
    endLat: seg.endLat,
    endLng: seg.endLng
  })) || [];

  const envelope: RealtimeEventEnvelope = {
    eventId: crypto.randomUUID(),
    eventType: 'EMERGENCY_UPDATED' as RealtimeEventType,
    schemaVersion: 1,
    occurredAt: new Date().toISOString(),
    seq: 0,
    payload: {
      emergencyId,
      ambulanceId,
      freshness: 'LIVE',
      requiresRefetch: false
    }
  };

  realtimeBus.emit('event', envelope);
  realtimeBus.emit('EMERGENCY_UPDATED', envelope);
}

export default {
  broadcastAmbulanceLocationUpdate,
  broadcastSegmentStatusChanged,
  broadcastEmergencyUpdated
};
