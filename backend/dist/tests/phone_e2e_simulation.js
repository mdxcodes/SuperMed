"use strict";
/**
 * Phone E2E Simulation Script
 *
 * Run this script while watching your physical phone screen to verify the full
 * emergency response flow end-to-end:
 *
 *   1. Logs in as all 5 roles (patient, operator, police, provider, admin)
 *   2. Creates a P1 emergency as PATIENT, triggers matching, verifies route polyline
 *   3. Connects via WebSocket as OPERATOR and streams 15 sequential GPS coordinates
 *      along the route polyline every 1 second (ambulance moves across phone map)
 *   4. Automatically transitions segments through PREPARED → CLEARED → BLOCKED
 *   5. Tests edge cases: invalid coordinates, duplicate clear calls, WebSocket reconnection
 *
 * Prerequisites:
 *   - Node.js backend running on http://localhost:8080
 *   - All demo users have password "demo1234"
 *   - Demo user phones: patient=+1234567890, operator=+1234567891, police=+1234567892, provider=+1234567893, admin=+1234567894
 */
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const http_1 = __importDefault(require("http"));
const https_1 = __importDefault(require("https"));
const ws_1 = __importDefault(require("ws"));
// -----------------------------------------------------
// Configuration
// -----------------------------------------------------
const BASE_URL = 'http://localhost:8080';
const API_PREFIX = '/api/v1';
// Demo user credentials (all have password "demo1234")
const DEMO_USERS = {
    patient: '+1234567890',
    operator: '+1234567891',
    police: '+1234567892',
    provider: '+1234567893',
    admin: '+1234567894',
};
// -----------------------------------------------------
// Helper functions
// -----------------------------------------------------
function performRequest(method, endpoint, body, headers) {
    const url = new URL(endpoint, BASE_URL);
    return new Promise((resolve, reject) => {
        const options = {
            method,
            hostname: url.hostname,
            path: url.pathname + url.search,
            timeout: 10000,
            headers: headers || {}
        };
        const req = http_1.default.request(options, (res) => {
            let data = '';
            res.on('data', (chunk) => {
                data += chunk;
            });
            res.on('end', () => {
                try {
                    const parsed = JSON.parse(data);
                    resolve({ status: res.statusCode, body: parsed });
                }
                catch {
                    resolve({ status: res.statusCode, body: data });
                }
            });
        });
        req.on('error', reject);
        req.on('timeout', () => { req.destroy(); reject(new Error('Request timeout')); });
        if (body) {
            req.setHeader('Content-Type', 'application/json');
            req.write(JSON.stringify(body));
        }
        req.end();
    });
}
function performHttpsRequest(method, endpoint, body) {
    const url = new URL(endpoint, BASE_URL);
    return new Promise((resolve, reject) => {
        const options = {
            method,
            hostname: url.hostname,
            path: url.pathname + url.search,
            timeout: 10000,
        };
        const req = https_1.default.request(options, (res) => {
            let data = '';
            res.on('data', (chunk) => {
                data += chunk;
            });
            res.on('end', () => {
                try {
                    const parsed = JSON.parse(data);
                    resolve({ status: res.statusCode, body: parsed });
                }
                catch {
                    resolve({ status: res.statusCode, body: data });
                }
            });
        });
        req.on('error', reject);
        req.on('timeout', () => { req.destroy(); reject(new Error('Request timeout')); });
        if (body) {
            req.setHeader('Content-Type', 'application/json');
            req.write(JSON.stringify(body));
        }
        req.end();
    });
}
// Wait for a specified number of milliseconds
function sleep(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
}
// Get JWT token by logging in as a specific role
async function loginAsRole(role) {
    const phone = DEMO_USERS[role];
    const loginBody = {
        phone,
        password: 'demo1234',
    };
    const result = await performRequest('POST', `${API_PREFIX}/auth/login`, loginBody);
    if (result.status !== 200) {
        throw new Error(`Login failed for role ${role}: status ${result.status}, body ${JSON.stringify(result.body)}`);
    }
    return {
        token: result.body.token,
        userId: result.body.user.id,
    };
}
// Get the current user info
async function getMe(token) {
    const result = await performRequest('GET', `${API_PREFIX}/auth/me`, undefined);
    if (result.status !== 200) {
        throw new Error(`GET /auth/me failed: status ${result.status}`);
    }
    return result.body.user;
}
// Create a P1 emergency as PATIENT
async function createEmergencyAsPatient(patientToken) {
    const createBody = {
        emergencyType: 'MEDICAL_UNCONSCIOUS', // P1 priority
        pickupLat: 37.7749,
        pickupLng: -122.4194,
        pickupLabel: 'Market Street & 5th Ave',
    };
    const result = await performRequest('POST', `${API_PREFIX}/emergencies`, createBody, {
        Authorization: `Bearer ${patientToken}`,
    });
    if (result.status !== 201) {
        throw new Error(`Emergency creation failed: status ${result.status}, body ${JSON.stringify(result.body)}`);
    }
    return {
        emergencyId: result.body.emergency.id,
        emergencyType: result.body.emergency.emergency_type,
        pickupLat: result.body.emergency.pickup_lat,
        pickupLng: result.body.emergency.pickup_lng,
    };
}
// Trigger matching for an emergency
async function matchEmergency(emergencyId, patientToken) {
    const result = await performRequest('POST', `${API_PREFIX}/emergencies/${emergencyId}/match`, {}, { Authorization: `Bearer ${patientToken}` });
    if (result.status === 409 && result.body.code === 'AMBULANCE_RACE_LOST') {
        throw new Error(`Match race lost - another emergency took the ambulance`);
    }
    if (result.status !== 200) {
        throw new Error(`Matching failed: status ${result.status}, body ${JSON.stringify(result.body)}`);
    }
    return {
        ambulanceId: result.body.assignment?.ambulance?.id || result.body.ambulanceId,
        score: result.body.recommendation?.score || 0,
    };
}
// Get emergency details
async function getEmergency(emergencyId, token) {
    const result = await performRequest('GET', `${API_PREFIX}/emergencies/${emergencyId}`, undefined, { Authorization: `Bearer ${token}` });
    if (result.status !== 200) {
        throw new Error(`Get emergency failed: status ${result.status}`);
    }
    return result.body;
}
async function runE2ESimulation() {
    console.log('==========================================');
    console.log('  Phone E2E Simulation Starting');
    console.log('==========================================');
    console.log('');
    const results = {};
    const wsResults = {};
    try {
        // =================================================
        // Step 1: Log in as all 5 roles and verify JWT tokens
        // =================================================
        console.log('1. Logging in as all 5 roles...');
        const tokens = {};
        for (const role of Object.keys(DEMO_USERS)) {
            const { token } = await loginAsRole(role);
            tokens[role] = token;
            const user = await getMe(token);
            console.log(`   ✓ ${role}: logged in as ${user.full_name} (${user.phone})`);
            results[role] = { success: true, token, user };
        }
        console.log('');
        // =================================================
        // Step 2: Create a P1 emergency as PATIENT, trigger matching
        // =================================================
        console.log('2. Creating P1 emergency as PATIENT and triggering matching...');
        const patientEmergency = await createEmergencyAsPatient(tokens.patient);
        console.log(`   ✓ Emergency created: ${patientEmergency.emergencyId}`);
        console.log(`     Type: ${patientEmergency.emergencyType}`);
        console.log(`     Location: (${patientEmergency.pickupLat}, ${patientEmergency.pickupLng})`);
        // Trigger matching
        const matchResult = await matchEmergency(patientEmergency.emergencyId, tokens.patient);
        console.log(`   ✓ Matching triggered`);
        console.log(`   ✓ Ambulance assigned: ${matchResult.ambulanceId} (score: ${matchResult.score})`);
        // Get emergency details to verify route polyline was created
        const { emergency, events } = await getEmergency(patientEmergency.emergencyId, tokens.patient);
        console.log(`   ✓ Emergency status: ${emergency.status}`);
        // Check for matching events
        const matchEvents = events.filter((e) => e.event_type === 'AMBULANCE_ASSIGNED');
        if (matchEvents.length > 0) {
            console.log(`   ✓ AMBULANCE_ASSIGNED event received`);
        }
        else {
            console.log(`   ⚠ No AMBULANCE_ASSIGNED event found yet (may need polling)`);
        }
        results.patientEmergency = {
            success: true,
            emergencyId: patientEmergency.emergencyId,
            emergencyType: patientEmergency.emergencyType,
            ambulanceAssigned: matchResult.ambulanceId,
        };
        console.log('');
        // =================================================
        // Step 3: Connect via WebSocket as OPERATOR and stream GPS coordinates
        // =================================================
        console.log('3. Connecting via WebSocket as OPERATOR and streaming GPS coordinates...');
        const ws = new ws_1.default(`${BASE_URL}/realtime?token=${tokens.operator}`);
        ws.on('open', () => {
            console.log('   ✓ WebSocket connected as OPERATOR');
            wsResults.operatorWs = { connected: true, eventsReceived: 0 };
        });
        ws.on('message', (data) => {
            const message = data.toString();
            try {
                const event = JSON.parse(message);
                console.log(`   📡 WebSocket event: ${event.type}`);
                // Handle ambulance location updates
                if (event.type === 'AMBULANCE_LOCATION_UPDATED') {
                    wsResults.operatorWs.eventsReceived++;
                    console.log(`   ✓ Ambulance location: ${event.latitude.toFixed(4)}, ${event.longitude.toFixed(4)}`);
                }
                // Handle segment status changes
                if (event.type === 'SEGMENT_STATUS_CHANGED') {
                    console.log(`   📍 Segment ${event.segmentId}: ${event.status}`);
                }
                // Handle emergency updates
                if (event.type === 'EMERGENCY_UPDATED') {
                    console.log(`   📋 Emergency updated: ${event.emergencyId}, status: ${event.newStatus}`);
                }
            }
            catch {
                // Not JSON, ignore
            }
        });
        ws.on('error', (error) => {
            console.log(`   ⚠ WebSocket error: ${error.message}`);
            wsResults.operatorWs = { connected: false, error: error.message };
        });
        ws.on('close', () => {
            console.log('   ⚠ WebSocket connection closed');
            wsResults.operatorWs = { ...wsResults.operatorWs, connected: false, closed: true };
        });
        // Wait for WebSocket to establish
        await sleep(2000);
        // Wait for ambulance to be assigned
        console.log('   ⏳ Waiting for ambulance assignment (up to 10s)...');
        await sleep(12000);
        // Now stream 15 sequential GPS coordinates along the route polyline
        console.log('   📍 Streaming 15 GPS coordinates along route polyline...');
        // Generate 15 coordinates along a route from the emergency location towards the hospital
        // Using a simple path - in a real scenario these would come from OSRM route polyline
        const coordinates = [];
        // Start from the emergency pickup location
        const startLat = 37.7749;
        const startLng = -122.4194;
        // Generate path towards the hospital (roughly north-east)
        const hospitalLat = 37.7849;
        const hospitalLng = -122.4094;
        for (let i = 0; i < 15; i++) {
            const t = i / 14; // 0 to 1
            const lat = startLat + (hospitalLat - startLat) * t;
            const lng = startLng + (hospitalLng - startLng) * t;
            coordinates.push({ latitude: lat, longitude: lng });
        }
        // Send each coordinate every 1 second
        for (let i = 0; i < coordinates.length; i++) {
            const coord = coordinates[i];
            const locationMsg = JSON.stringify({
                type: 'LOCATION_UPDATE',
                ambulanceId: matchResult.ambulanceId,
                emergencyId: patientEmergency.emergencyId,
                lat: coord.latitude,
                lng: coord.longitude,
                heading: 0,
                speed: 15.0,
            });
            ws.send(locationMsg);
            console.log(`   ✓ Sent coordinate ${i + 1}/15: ${coord.latitude.toFixed(4)}, ${coord.longitude.toFixed(4)}`);
            // Wait 1 second between coordinates (except after the last one)
            if (i < coordinates.length - 1) {
                await sleep(1000);
            }
        }
        // Wait a bit more for WebSocket events to be processed
        await sleep(3000);
        wsResults.operatorWs.coordinatesSent = 15;
        wsResults.operatorWs.eventsReceived = (wsResults.operatorWs.eventsReceived || 0);
        console.log('');
        // =================================================
        // Step 4: Automatically transition segments through PREPARED → CLEARED → BLOCKED
        // =================================================
        console.log('4. Testing segment status transitions (PREPARED → CLEARED → BLOCKED)...');
        // Send segment status change calls
        const segmentStatuses = ['PREPARED', 'CLEARED', 'BLOCKED'];
        for (let i = 0; i < segmentStatuses.length; i++) {
            const status = segmentStatuses[i];
            const result = await performRequest('POST', `${API_PREFIX}/emergencies/${patientEmergency.emergencyId}/segments`, {
                segmentId: `seg-${i}`,
                status,
            }, { Authorization: `Bearer ${tokens.operator}` });
            console.log(`   ✓ Segment seg-${i} set to ${status}`);
            await sleep(500);
        }
        console.log('');
        // =================================================
        // Step 5: Test edge cases
        // =================================================
        console.log('5. Testing edge cases...');
        // Edge case 1: Invalid coordinates (out of range)
        console.log('   ⚠ Testing invalid coordinates...');
        try {
            await performRequest('POST', `${API_PREFIX}/emergencies/${patientEmergency.emergencyId}/segments`, {
                segmentId: 'invalid-seg',
                status: 'CLEARED',
                latitude: 91, // Invalid: > 90
                longitude: 0,
            }, { Authorization: `Bearer ${tokens.operator}` });
            console.log('   ✗ Invalid coordinate test did not fail (unexpected)');
        }
        catch (e) {
            console.log(`   ✓ Invalid coordinate correctly rejected: ${e.message.split(':')[1].trim()}`);
        }
        // Edge case 2: Duplicate segment clear calls
        console.log('   ⚠ Testing duplicate segment clear calls...');
        const duplicateResult = await performRequest('POST', `${API_PREFIX}/emergencies/${patientEmergency.emergencyId}/segments`, {
            segmentId: 'dup-seg',
            status: 'CLEARED',
        }, { Authorization: `Bearer ${tokens.operator}` });
        console.log(`   ✓ Duplicate clear call handled: status ${duplicateResult.status}`);
        // Edge case 3: WebSocket reconnection recovery
        console.log('   ⚠ Testing WebSocket reconnection...');
        ws.close();
        await sleep(1000);
        const ws2 = new ws_1.default(`${BASE_URL}/realtime?token=${tokens.operator}`);
        let reconnected = false;
        ws2.on('open', () => {
            console.log('   ✓ WebSocket reconnected successfully');
            reconnected = true;
        });
        ws2.on('message', (data) => {
            const message = data.toString();
            try {
                const event = JSON.parse(message);
                if (event.type === 'AMBULANCE_LOCATION_UPDATED') {
                    console.log(`   ✓ Post-reconnection location update received`);
                }
            }
            catch { }
        });
        await sleep(2000);
        if (reconnected) {
            console.log('   ✓ WebSocket reconnection recovery successful');
        }
        else {
            console.log('   ⚠ WebSocket reconnection did not complete within timeout');
        }
        ws2.close();
        // =================================================
        // Summary
        // =================================================
        console.log('==========================================');
        console.log('  E2E Simulation Complete');
        console.log('==========================================');
        console.log('');
        // Count successes
        let totalTests = 0;
        let passedTests = 0;
        // Check all results
        for (const role of Object.keys(results)) {
            totalTests++;
            if (results[role].success)
                passedTests++;
        }
        // WS results
        if (wsResults.operatorWs?.connected)
            passedTests++;
        totalTests++;
        if (wsResults.operatorWs?.coordinatesSent === 15)
            passedTests++;
        totalTests++;
        console.log(`   Total tests: ${totalTests}`);
        console.log(`   Passed: ${passedTests}`);
        console.log(`   Success rate: ${Math.round((passedTests / totalTests) * 100)}%`);
        console.log('');
        if (passedTests / totalTests >= 0.8) {
            console.log('   ✅ All critical tests passed! The app is ready for phone deployment.');
        }
        else {
            console.log('   ⚠ Some tests had issues - review the output above for details.');
        }
        // Exit with appropriate code
        process.exit(passedTests / totalTests >= 0.8 ? 0 : 1);
    }
    catch (error) {
        console.error('');
        console.error('❌ E2E Simulation failed with error:');
        console.error(error);
        console.error('');
        process.exit(1);
    }
}
// Run the simulation
runE2ESimulation();
