# Mobile Device Testing Guide

## APK Location
The debug APK is located at:
```
/secondary/Ambulance_Emergency Responder/clean-project/android_app/app/build/outputs/apk/debug/app-debug.apk
```

## Installation Methods

### Method 1: Direct APK Transfer (Recommended)
1. Connect your mobile device to your computer via USB
2. Copy the APK file to your device
3. On the device, tap the APK to install
4. OR use `adb install app-debug.apk` from your computer

### Method 2: Send to Yourself
1. Email the APK to yourself
2. Open the email on your mobile device
3. Tap the attachment to download and install

### Method 3: QR Code
1. Upload the APK to a file sharing service
2. Generate a QR code
3. Scan on your mobile device

## Prerequisites for Testing

### Network Configuration
- **Emulator**: Use `10.0.2.2:8080` (Android's localhost maps to host machine)
- **Real Device**: Use your computer's local IP address (e.g., `192.168.x.x:8080`)
- Ensure both computer and mobile device are on the same Wi-Fi network

### Backend Server
The Node.js backend must be running:
```
cd /secondary/Ambulance_Emergency Responder/clean-project/backend
npm run dev
```

The API will be available at `http://localhost:8080/api/v1`

### Required Permissions
When installing, the app requests:
- **Location** (GPS/Network) - for ambulance tracking
- **Storage** - for offline maps and data
- **Network** - for WebSocket and API calls
- **Phone** - for user identification

### Demo Credentials
All users use password `demo1234`:

| Role | Email/Phone | Purpose |
|------|-------------|---------|
| Patient | `patient@example.test` / `9000000001` | Create emergencies, view matches |
| Operator | `operator@example.test` / `9000000002` | Track assignments, simulate drives |
| Traffic Police | `police@example.test` / `9000000003` | Clear route segments |
| Provider | `provider@example.test` / `9000000004` | Manage ambulance fleet |
| Admin | `admin@example.test` / `9000000005` | View all emergencies, audit logs |

## Testing Sequence

### 1. Patient Dashboard Test (Step 5)
1. Login as `patient@example.test` / `demo1234`
2. Tap "Create Emergency"
3. Select "Unconscious patient" (auto-selects P1 priority)
4. Tap assessment: Unconscious ✓
5. Tap "Use Demo Location" (pre-sets at Indore: 22.7196, 75.8577)
6. Tap "Submit Emergency"
7. **Wait ~5 seconds** for the 5s polling loop to find an ambulance match
8. Screen should automatically navigate to LiveEmergencyMapWidget
9. Verify:
   - Ambulance marker appears on OSM map
   - 4 route segments initially blueGrey (PENDING)
   - "Center on Ambulance" FAB works
   - Key verification: "Once an ambulance is matched, render LiveEmergencyMap subscribed to that emergencyId via WebSocketManager, showing the assigned ambulance approaching and corridor segments turning green in real time."

### 2. Operator Dashboard Test
1. Login as `operator@example.test` / `demo1234`
2. Observe the LiveEmergencyMap from Patient test (or start fresh)
3. Toggle "Simulate Drive" Switch ON
4. Ambulance should start moving along route points every 1.5s
5. Verify smooth animation with heading rotation (Transform.rotate)
6. Check the right-panel SegmentStatusTable updates colors in real time
7. Observe _LiveActivityLog shows location updates from WebSocket
8. Verify segment statuses change: prepared→orange, cleared→green, etc.

### 3. Traffic Police Dashboard Test
1. Login as `police@example.test` / `demo1234`
2. Observe the map with route and segments
3. Check _SegmentStatusSummary at top shows live status from WebSocket
4. See "Active Tasks" list with route segments
5. Tap a segment, select "Clear" action
6. Verify POST /api/v1/route-segments/:id/clear is called
7. SnackBar shows "Corridor cleared"
8. Segment turns green on map immediately
9. _SegmentStatusSummary badge updates color

### 4. Admin Dashboard Test
1. Login as `admin@example.test` / `demo1234`
2. View "Emergency operations" screen - list of all emergencies
3. Tap on an active emergency card
4. Navigates to read-only LiveEmergencyMap detail view
5. Verify:
   - Ambulance marker shows live GPS position
   - Segments color-coded based on corridor cleared/total
   - NO "Simulate Drive" toggle (read-only mode)
   - "Center on Ambulance" FAB still works
   - Patient pickup (red pin) and hospital destination (green hospital) markers visible

## Known UI/UX Considerations

### Color Blindness
- Segment status colors: green, orange, red, blueGrey
- Segment labels always include text status (not color-only)
- Marker labels and detail sheets restate status in text

### Demo Locations (No GPS Required)
Three preset locations at Indore area:
- **Base**: 22.7196, 75.8577
- **Nearby 1**: 22.7230, 75.8610
- **Nearby 2**: 22.7150, 75.8500

All screens use these presets by default, so GPS permissions are not required for demos.

### Build Verification
After any code changes, always run:
```
cd /secondary/Ambulance_Emergency Responder/clean-project/android_app
./gradlew assembleDebug
```
This must succeed before testing.

### Common Issues
1. **WebSocket connection fails**: Ensure backend server is running (`npm run dev`)
2. **API calls fail**: Verify correct API base URL (10.0.2.2:8080 for emulator, actual IP for real device)
3. **Location not updating**: Ensure device has location permissions enabled
4. **APK install blocked**: Allow installation from unknown sources in device settings

## Rollback / Verification
If anything fails, verify the build:
```
./gradlew assembleDebug
```
All recent changes maintain build success (verified: BUILD SUCCESSFUL in 1-2s after each edit).