# Backend API Audit Report

## Flutter App Expected API Contracts

### Authentication Endpoints
| Method | Endpoint | Purpose |
|--------|----------|---------|
| POST | `/auth/login` | User login - returns accessToken, refreshToken, user |
| POST | `/auth/refresh` | Refresh access token |

### Patient Emergency Endpoints
| Method | Endpoint | Purpose |
|--------|----------|---------|
| POST | `/emergencies` | Create emergency request |
| GET | `/emergencies/:id` | Get emergency status |
| GET | `/emergencies/:id/poll` | Poll emergency status |
| POST | `/emergencies/:id/cancel` | Cancel emergency |

### Operator Endpoints (MISSING - Need Implementation)
| Method | Endpoint | Purpose |
|--------|----------|---------|
| GET | `/operator/assignment` | Get authenticated operator's current assignment |
| GET | `/operator/assignments` | Get assignments authorized for current operator |
| POST | `/operator/assignments/:id/accept` | Accept a pending assignment |
| POST | `/operator/assignments/:id/trip-state` | Request authorized trip-state transition |

---

## Data Models Expected by Flutter

### OperatorAssignment
```json
{
  "id": "string",
  "emergencyId": "string",
  "emergencyType": "CARDIAC|TRAUMA|BREATHING|BLEEDING|UNCONSCIOUS|PREGNANCY|OTHER",
  "priority": "P1|P2|P3",
  "status": "REQUESTED|ASSESSING|AMBULANCE_MATCHING|AMBULANCE_ASSIGNED|CANCELLED|NO_AMBULANCE_AVAILABLE|COMPLETED",
  "pickupLocation": {"latitude": 0, "longitude": 0, "address": "string", "landmark": "string", "accuracy": 0},
  "hospitalLocation": {"latitude": 0, "longitude": 0, "address": "string", "landmark": "string", "accuracy": 0},
  "patientAssessment": {"consciousness": "YES|NO|UNKNOWN", "breathing": "NORMAL|DIFFICULTY|NOT_BREATHING|UNKNOWN", "bleeding": "NONE|MINOR|SEVERE|UNKNOWN", "ageGroup": "CHILD|ADULT|ELDERLY|UNKNOWN", "additionalNotes": "string"},
  "patientId": "string",
  "patientPhone": "string?",
  "callerPhone": "string?",
  "notes": "string?",
  "ambulance": {"id": "string", "callSign": "string", "type": "BLS|ALS|ICU|NEONATAL|OTHER", "providerName": "string?", "currentLatitude": 0, "currentLongitude": 0, "capabilities": ["string"]},
  "estimatedArrivalMinutes": "number?",
  "assignmentStatus": "PENDING|ACCEPTED|EXPIRED|REJECTED|CANCELLED|REASSIGNED",
  "assignedAt": "ISO8601 datetime",
  "acceptedAt": "ISO8601 datetime?",
  "startedAt": "ISO8601 datetime?",
  "completedAt": "ISO8601 datetime?",
  "currentTripState": "ASSIGNED|ACCEPTED|EN_ROUTE_TO_PATIENT|PATIENT_REACHED|PATIENT_ONBOARD|EN_ROUTE_TO_HOSPITAL|ARRIVED_AT_HOSPITAL|COMPLETED|CANCELLED"
}
```

### TripState Transitions (Server-side enforcement required)
```
ASSIGNED → ACCEPTED → EN_ROUTE_TO_PATIENT → PATIENT_REACHED → PATIENT_ONBOARD → EN_ROUTE_TO_HOSPITAL → ARRIVED_AT_HOSPITAL → COMPLETED
                    ↳ CANCELLED (at any point)
```

### AssignmentStatus Transitions
```
PENDING → ACCEPTED → (trip states)
PENDING → EXPIRED (timeout)
PENDING → REJECTED (operator rejects)
PENDING → CANCELLED (system cancels)
PENDING → REASSIGNED (reassigned to different operator)
```

---

## Required Backend Implementation

### Phase 1: Database Schema
- Users table (id, email, password_hash, name, role, phone, is_active, created_at)
- Ambulances table (id, call_sign, type, provider_id, current_lat, current_lng, capabilities, is_active)
- Operators table (id, user_id, ambulance_id, is_active, qualifications)
- Emergencies table (id, type, priority, status, patient_id, assessment_json, location_json, hospital_location_json, patient_phone, caller_phone, notes, assigned_ambulance_id, assigned_operator_id, created_at, updated_at, assigned_at, completed_at)
- Assignments table (id, emergency_id, operator_id, ambulance_id, assignment_status, assigned_at, accepted_at, started_at, completed_at, current_trip_state)
- EmergencyEvents table (id, emergency_id, event_type, actor_id, actor_role, details_json, created_at)

### Phase 2: Authentication
- JWT-based authentication with access/refresh tokens
- Role-based access control (PATIENT, AMBULANCE_OPERATOR, TRAFFIC_POLICE, ADMIN)

### Phase 3: Patient Emergency Endpoints
- Create emergency with matching logic
- Get/poll emergency status
- Cancel emergency

### Phase 4: Operator Endpoints (PRIORITY)
- GET /operator/assignment - Current active assignment
- GET /operator/assignments - All assignments for operator
- POST /operator/assignments/:id/accept - Atomic acceptance with concurrency control
- POST /operator/assignments/:id/trip-state - Validated trip state transitions

### Phase 5: Concurrency & State Machine
- Atomic assignment acceptance using database transactions
- Server-side trip state validation
- Event logging for audit trail

### Phase 6: Tests
- Backend integration tests for all operator endpoints
- Flutter widget/integration tests

### Phase 7: End-to-End Verification
- Real scenario with patient + operator
- Physical device APK test