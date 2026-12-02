#!/bin/bash
# Initialize SQLite database with all Prisma schema tables

DB_PATH="/secondary/Ambulance_Emergency Responder/clean-project/android_app/backend/dev.db"

# Remove existing database
rm -f "$DB_PATH" "$DB_PATH-journal"

# Create database with all tables from Prisma schema
# Prisma model names map to SQLite table names. Unquoted names are folded to lowercase
# by SQLite, but Prisma Client uses the model name as-is. We create tables without quotes
# so SQLite uses default case folding, and Prisma maps them correctly.

sqlite3 "$DB_PATH" << 'SQL'
CREATE TABLE IF NOT EXISTS User (
  id TEXT NOT NULL PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  passwordHash TEXT NOT NULL,
  name TEXT,
  role TEXT NOT NULL,
  phone TEXT,
  avatarUrl TEXT,
  isActive INTEGER NOT NULL DEFAULT 1,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

-- Insert the system user required by setup.ts
INSERT OR IGNORE INTO User (id, email, passwordHash, name, role, isActive)
VALUES ('system-init', 'system@internal', 'system', 'System', 'ADMIN', 1);

CREATE TABLE IF NOT EXISTS OperatorProfile (
  id TEXT NOT NULL PRIMARY KEY,
  userId TEXT NOT NULL UNIQUE,
  ambulanceId TEXT,
  isActive Boolean DEFAULT true,
  qualifications TEXT DEFAULT '',
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS AmbulanceProvider (
  id TEXT NOT NULL PRIMARY KEY,
  userId TEXT NOT NULL UNIQUE,
  name TEXT,
  contactPhone TEXT,
  contactEmail TEXT,
  isActive Boolean DEFAULT true,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS TrafficPoliceProfile (
  id TEXT NOT NULL PRIMARY KEY,
  userId TEXT NOT NULL UNIQUE,
  badgeNumber TEXT,
  department TEXT,
  isActive Boolean DEFAULT true,
  qualifications TEXT DEFAULT '',
  dutyStatus TEXT DEFAULT 'OFF_DUTY',
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS Ambulance (
  id TEXT NOT NULL PRIMARY KEY,
  callSign TEXT NOT NULL UNIQUE,
  type TEXT,
  providerId TEXT,
  providerName TEXT,
  currentLat REAL,
  currentLng REAL,
  heading REAL,
  lastLocationAt DATETIME,
  capabilities TEXT DEFAULT '',
  status TEXT DEFAULT 'AVAILABLE',
  isActive Boolean DEFAULT true,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS Equipment (
  id TEXT NOT NULL PRIMARY KEY,
  ambulanceId TEXT,
  name TEXT,
  category TEXT,
  quantity INTEGER DEFAULT 1,
  isMandatory Boolean DEFAULT false,
  isFunctional Boolean DEFAULT true,
  expiryDate DATETIME,
  notes TEXT,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS AmbulanceInspection (
  id TEXT NOT NULL PRIMARY KEY,
  ambulanceId TEXT,
  inspectorId TEXT,
  outcome TEXT,
  checklistItems TEXT,
  mandatoryEquipmentChecks TEXT,
  documentChecks TEXT,
  failedItems TEXT,
  notes TEXT,
  inspectedAt DATETIME NOT NULL DEFAULT (datetime('now')),
  validUntil DATETIME,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS Emergency (
  id TEXT NOT NULL PRIMARY KEY,
  type TEXT,
  priority TEXT,
  status TEXT DEFAULT 'REQUESTED',
  patientId TEXT,
  assessment TEXT,
  location TEXT,
  hospitalLocation TEXT,
  patientPhone TEXT,
  callerPhone TEXT,
  notes TEXT,
  pickupLat REAL,
  pickupLng REAL,
  destinationLat REAL,
  destinationLng REAL,
  routePolyline TEXT,
  assignedAmbulanceId TEXT,
  assignedOperatorId TEXT,
  assignedAt DATETIME,
  completedAt DATETIME,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS Assignment (
  id TEXT NOT NULL PRIMARY KEY,
  emergencyId TEXT NOT NULL UNIQUE,
  operatorId TEXT,
  ambulanceId TEXT,
  assignmentStatus TEXT DEFAULT 'PENDING',
  currentTripState TEXT DEFAULT 'ASSIGNED',
  assignedAt DATETIME NOT NULL DEFAULT (datetime('now')),
  acceptedAt DATETIME,
  startedAt DATETIME,
  completedAt DATETIME,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS EmergencyEvent (
  id TEXT NOT NULL PRIMARY KEY,
  emergencyId TEXT,
  eventType TEXT,
  actorId TEXT,
  actorRole TEXT,
  details TEXT,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  actor TEXT
);

CREATE TABLE IF NOT EXISTS RefreshToken (
  id TEXT NOT NULL PRIMARY KEY,
  token TEXT NOT NULL UNIQUE,
  userId TEXT,
  expiresAt DATETIME,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  user TEXT
);

CREATE TABLE IF NOT EXISTS Junction (
  id TEXT NOT NULL PRIMARY KEY,
  name TEXT,
  description TEXT,
  latitude REAL,
  longitude REAL,
  approachDirections TEXT DEFAULT '',
  signalState TEXT DEFAULT 'UNKNOWN',
  isActive Boolean DEFAULT true,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS RouteSegment (
  id TEXT NOT NULL PRIMARY KEY,
  corridorId TEXT,
  emergencyId TEXT,
  junctionId TEXT,
  routePhase TEXT,
  sequenceOrder INTEGER,
  name TEXT,
  status TEXT DEFAULT 'PENDING',
  assignedOfficerId TEXT,
  ambulanceEtaMinutes INTEGER,
  startLat REAL,
  startLng REAL,
  endLat REAL,
  endLng REAL,
  clearedByOfficerId TEXT,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS ClearanceTask (
  id TEXT NOT NULL PRIMARY KEY,
  routeSegmentId TEXT,
  emergencyId TEXT,
  assignedOfficerId TEXT,
  assignmentMethod TEXT DEFAULT 'UNASSIGNED',
  taskStatus TEXT DEFAULT 'PENDING',
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  notifiedAt DATETIME,
  preparedAt DATETIME,
  clearedAt DATETIME,
  passedAt DATETIME,
  blockageReason TEXT,
  blockageNotes TEXT,
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now')),
  assignedOfficer TEXT,
  emergency TEXT,
  routeSegment TEXT
);

CREATE TABLE IF NOT EXISTS ClearanceTaskEvent (
  id TEXT NOT NULL PRIMARY KEY,
  clearanceTaskId TEXT,
  eventType TEXT,
  actorId TEXT,
  actorRole TEXT,
  details TEXT,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  actor TEXT
);

CREATE TABLE IF NOT EXISTS Corridor (
  id TEXT NOT NULL PRIMARY KEY,
  emergencyId TEXT NOT NULL UNIQUE,
  currentRoutePhase TEXT DEFAULT 'TO_PATIENT',
  corridorStatus TEXT DEFAULT 'ACTIVE',
  routeChangeReason TEXT,
  completedAt DATETIME,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS CorridorEvent (
  id TEXT NOT NULL PRIMARY KEY,
  corridorId TEXT,
  eventType TEXT,
  actorId TEXT,
  actorRole TEXT,
  details TEXT,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  actor TEXT
);

CREATE TABLE IF NOT EXISTS AssignmentDecision (
  id TEXT NOT NULL PRIMARY KEY,
  clearanceTaskId TEXT,
  routeSegmentId TEXT,
  emergencyId TEXT,
  corridorId TEXT,
  assignmentMethod TEXT,
  selectedOfficerId TEXT,
  junctionId TEXT,
  junctionName TEXT,
  distanceMetres REAL,
  locationSourceUsed TEXT,
  locationUpdatedAt DATETIME,
  officerWorkloadAtSelection INT,
  eligibleCandidateCount INT,
  consideredCandidateCount INT,
  noCandidateReason TEXT,
  candidateDetails TEXT,
  assignedByUserId TEXT,
  decidedAt DATETIME NOT NULL DEFAULT (datetime('now')),
  routeSegment TEXT,
  clearanceTask TEXT
);

CREATE TABLE IF NOT EXISTS EventOutbox (
  id TEXT NOT NULL PRIMARY KEY,
  seq INTEGER NOT NULL UNIQUE,
  eventType TEXT NOT NULL,
  schemaVersion INTEGER DEFAULT 1,
  occurredAt DATETIME NOT NULL DEFAULT (datetime('now')),
  officerId TEXT,
  emergencyId TEXT,
  operatorId TEXT,
  role TEXT,
  payload TEXT,
  publishedAt DATETIME
);

CREATE TABLE IF NOT EXISTS RealtimeSession (
  id TEXT NOT NULL PRIMARY KEY,
  userId TEXT,
  status TEXT DEFAULT 'CONNECTED',
  closeReason TEXT,
  clientInstanceId TEXT,
  reconnectCount INTEGER DEFAULT 0,
  supersedesSessionId TEXT,
  lastSubscribedAt DATETIME,
  lastSeenAt DATETIME,
  expiresAt DATETIME,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now')),
  connectedAt DATETIME NOT NULL DEFAULT (datetime('now')),
  disconnectedAt DATETIME
);

CREATE TABLE IF NOT EXISTS RealtimeSubscription (
  id TEXT NOT NULL PRIMARY KEY,
  sessionId TEXT,
  userId TEXT,
  scope TEXT,
  authorizedScope TEXT,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  updatedAt DATETIME NOT NULL DEFAULT (datetime('now')),
  expiresAt DATETIME,
  revokedAt DATETIME,
  user TEXT,
  session TEXT
);

CREATE TABLE IF NOT EXISTS AuditLog (
  id TEXT NOT NULL PRIMARY KEY,
  actorId TEXT,
  actorRole TEXT,
  action TEXT,
  targetType TEXT,
  targetId TEXT,
  metadata TEXT,
  createdAt DATETIME NOT NULL DEFAULT (datetime('now')),
  actor TEXT
);
SQL

echo "Database initialized successfully at $DB_PATH"
ls -la "$DB_PATH"