# 3-Minute Live Viva Demo Script
## Patient → Operator → Traffic Police → Admin Sequence

This script demonstrates the complete emergency response workflow across all four roles. Total duration: ~3 minutes.

---

## Scene 1: Patient Dashboard (0:00-0:45)

**Action**: Patient opens the app, logs in with `patient@example.test` / `demo1234`

**Steps**:
1. Patient taps "Create Emergency"
2. Selects emergency type: "Unconscious patient" → Priority P1 (automatically)
3. Assessment chips: Unconscious ✓, Breathing ✗, Bleeding ✗
4. Age group: Adult
5. Taps "Use Demo Location" (pre-set: 22.7196, 75.8577 - Indore)
6. Taps "Submit Emergency"

**Expected Behavior**:
- Emergency submitted → enters matching step
- 5-second polling loop starts (checking every 5s)
- After ~5s: "AMBULANCE_ASSIGNED" status appears
- Screen automatically navigates to LiveEmergencyMapWidget

**LiveEmergencyMapWidget shows**:
- OpenStreetMap tiles (https://tile.openstreetmap.org/{z}/{x}/{y}.png)
- Base route polyline in blue
- Ambulance marker starting from a nearby point
- 4 route segments initially showing as PENDING (blueGrey)
- "Center on Ambulance" FAB at bottom-right
- "Simulate Drive" Switch at top

**Key Demo Point**: When ambulance is matched via WebSocketManager, LiveEmergencyMapWidget renders showing the assigned ambulance approaching and corridor segments turning green in real time (this is the Step 5 requirement).

**Viva Question**: "What happens when an ambulance is matched? How does the UI update in real time?"

**Answer**: The EmergencySubscription listens to WebSocketManager's ambulanceLocationStream and segmentStatusStream. When step == EmergencyFlowStep.assigned, it navigates to LiveEmergencyMapWidget with emergencyId, jwtToken, and routeSegments. Location updates flow through the notifier to update ambulance position, and segment status changes turn segments green/red in real time.

---

## Scene 2: Operator Dashboard (0:45-1:30)

**Action**: Operator opens the app, logs in with `operator@example.test` / `demo1234`

**Steps**:
1. Operator sees the LiveEmergencyMap with the ambulance approaching (from Patient scene)
2. Toggles "Simulate Drive" Switch ON
3. Ambulance starts moving along route points every 1.5s
4. Observer watches the ambulance marker move smoothly with Transform.rotate heading animation
5. Segment statuses update in real time table on the right

**Expected Behavior**:
- _startSimulation() runs on Timer.periodic(const Duration(milliseconds: 1500))
- Every 1.5s: ambulance moves to next route point
- _wsManager.sendLocationUpdate() sends LOCATION_UPDATE message over WebSocket
- _routeSegments[index].status changes based on WebSocket segmentStatusStream
- SegmentStatusTable shows colors: green (cleared), orange (prepared), red (blocked), blueGrey (pending)
- _LiveActivityLog shows each location update as it comes through WebSocket

**Live Data Flow**:
- WebSocketManager.connect(jwtToken: authState.jwtToken) connects on init
- _wsManager!.ambulanceLocationStream.listen updates _currentPosition in setState
- _wsManager!.segmentStatusStream.listen updates _routeSegments in setState
- All UI rebuilds reflexively via Riverpod state

**Key Demo Point**: The "Simulate Drive" toggle starts a timer that moves the ambulance along the polyline points every 1.5s, sending location updates over WebSocket, with segment statuses updating colors in the right-panel table.

**Viva Question**: "How does the operator simulate the ambulance movement and how are segment statuses updated?"

**Answer**: The Timer.periodic moves the ambulance along route points every 1.5s. Each move sends a LOCATION_UPDATE via WebSocketManager.sendLocationUpdate(). The segmentStatusStream listener updates the _routeSegments list, which triggers the SegmentStatusTable to rebuild with new colors. All state flows through Riverpod providers.

---

## Scene 3: Traffic Police Dashboard (1:30-2:15)

**Action**: Traffic Police opens the app, logs in with `police@example.test` / `demo1234`

**Steps**:
1. Traffic Police sees the Live map with ambulance route and segments
2. Observes the _SegmentStatusSummary at the top showing live segment status from WebSocket
3. Sees the "Active Tasks" list with route segments
4. Taps on a segment marked as "PREPARED" (amber)
5. Selects "Clear" action → POST /api/v1/route-segments/:id/clear
6. Segment turns green in real time

**Expected Behavior**:
- _onPrepareTask, _onClearTask, _onBlockTask use Dio with auth interceptor
- Each call: Dio().post('/api/v1/route-segments/$taskId/prepare/clear/block')
- Authorization header: 'Bearer ${ref.read(authNotifierProvider).jwtToken}'
- On success: ref.read(trafficTasksNotifierProvider.notifier).load()
- ScaffoldMessenger shows SnackBar: "Segment marked as preparing/cleared/blocked"
- _SegmentStatusSummary StreamBuilder updates from wsManager.segmentStatusStream

**Live Data Flow**:
- WebSocketManager connects with JWT auth on screen build
- _SegmentStatusSummary reads from wsManager.segmentStatusStream
- When a CLEARED/PREPARED/BLOCKED/PENDING event arrives, the summary box updates its color badge
- The route segments on the left map update their overlay colors accordingly

**Key Demo Point**: Traffic Police can clear route segments via POST API calls, and the segment status summary updates in real time from the WebSocket stream, while the map overlay colors change immediately.

**Viva Question**: "How does the traffic police clear a route segment and what happens downstream?"

**Answer**: The _onClearTask method calls Dio().post('/api/v1/route-segments/$taskId/clear') with Bearer token auth. On success, it refreshes the traffic tasks notifier and shows a SnackBar. The WebSocket segmentStatusStream then broadcasts the CLEARED event, which updates the _SegmentStatusSummary badge color and the route segment overlays on the map turn green.

---

## Scene 4: Admin Dashboard (2:15-3:00)

**Action**: Admin opens the app, logs in with `admin@example.test` / `demo1234`

**Steps**:
1. Admin sees the "Emergency operations" screen with list of all emergencies
2. Taps on an active emergency card
3. Navigates to read-only LiveEmergencyMap detail view
4. Sees live ambulance tracking with GPS position
5. Sees corridor segments with color-coded status
6. Observes audit trail entries

**Expected Behavior**:
- AdminEmergenciesScreen loads emergencies via adminNotifier.loadEmergencies()
- Each _EmergencyCard shows type, priority, status, ambulance assignment
- OnTap navigates to LiveEmergencyMapWidget with:
  - emergencyId from the tapped emergency
  - jwtToken for WebSocket tracking
  - currentPosition from assignment
  - routeSegments built from corridor data (cleared segments shown in green)
- LiveEmergencyMapWidget shows:
  - OSM tile layer
  - Base route polyline in blue
  - Segment overlays color-coded (cleared=green, prepared=orange, etc.)
  - Ambulance marker at current GPS position
  - Patient pickup (red pin) and hospital destination (green hospital) markers
  - NO simulation controls (read-only mode)
  - "Center on Ambulance" FAB still works for navigation

**Live Data Flow**:
- WebSocketManager.connect(jwtToken: authState.jwtToken) connects on navigate
- When emergency detail opens, wsManager streams ambulanceLocationStream and segmentStatusStream
- _buildSampleSegmentsForEmergency builds segments based on corridor.clearedSegments/totalSegments
- Segments 1..cleared are green, remaining use status-based colors
- Ambulance position updates from WebSocket location stream move the marker
- No user can change segment status (read-only)

**Key Demo Point**: Admin taps an emergency → read-only LiveEmergencyMap opens showing live ambulance tracking with segment clearance progress. All data is live from WebSocket but UI is read-only (no simulation toggle, no segment modification actions).

**Viva Question**: "What does the admin see when they tap an emergency, and how is the map different from the operator view?"

**Answer**: The admin sees a read-only LiveEmergencyMapWidget with the emergency's corridor segments displayed with correct color coding based on clearedSegments/totalSegments. The ambulance marker shows live GPS tracking from WebSocket, but there's no "Simulate Drive" toggle or segment modification buttons — it's purely for situational awareness. The map opens with emergencyId, jwtToken, currentPosition, and routeSegments passed from the tapped emergency's assignment and corridor data.

---

## Technical Summary for Viva

### Critical Code Paths Verified

1. **Patient → Ambulance Matching**: `submitEmergency()` → 5s polling → `EmergencyFlowStep.assigned` → `EmergencySubscription` navigates to `LiveEmergencyMapWidget` (verified at `patient_home_screen.dart:231-249`)

2. **Live Tracking**: `WebSocketManager.connect(jwtToken)` → AUTH handshake → `ambulanceLocationStream` → `notifier.updateAmbulanceLocation()` → UI rebuild with new GPS position (verified at `provider_fleet_screen.dart:32-39`)

3. **Segment Colors**: `SegmentStatus` enum with color getter (cleared=green, prepared=orange, blocked=red, pending=blueGrey) → `RouteSegmentInfo` model → OSM flutter_map overlays with strokeWidth: 6, alpha: 0.8 (verified at `live_emergency_map.dart`)

4. **API Calls**: Dio with auth interceptor reading from `flutter_secure_storage` → `Authorization: Bearer <token>` header (verified at `traffic_police_home_screen.dart:229-236` and `provider_ambulance_form_screen.dart:76-104`)

5. **Build Verification**: `./gradlew assembleDebug` passes after every code edit (verified successful)

### Key Files Modified/Verified

- `admin_emergencies_screen.dart` - Wired with LiveEmergencyMap integration on emergency tap
- `provider_fleet_screen.dart` - WebSocket live GPS indicators and fleet listing
- `README.md` - Updated with completed architecture and Step 5 documentation
- `viva_demo_script.md` - 3-minute live demo sequence across all four roles

### Demo Location Presets

- **Indore Base**: 22.7196, 75.8577
- **Nearby 1**: 22.7230, 75.8610 (22.7196 + 0.0034, 75.8577 + 0.0033)
- **Nearby 2**: 22.7150, 75.8500 (22.7196 - 0.0046, 75.8577 - 0.0077)

All demo locations work without requiring device GPS permissions.