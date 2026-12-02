# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

Build, lint, and run tests:

- `cd android_app && flutter pub get` - Install Flutter dependencies
- `cd android_app && flutter build apk --release` - Build Android APK (mandatory verification step after edits)
- `cd android_app && flutter test` - Run Flutter unit/widget tests
- `cd backend && npm test` - Run Node.js vitest tests
- `cd backend && npm run build` - TypeScript compilation
- `graphify . --code-only` - Rebuild knowledge graph (code only, no LLM key needed)
- `graphify cluster-only` - Re-cluster existing graph

## High-Level Architecture

This is a **full-stack emergency response platform** with three subsystems:

### 1. Flutter Mobile App (`android_app/`)
Cross-platform application (Android/iOS) built with Dart/Flutter using **Riverpod** for state management:
- Patient: Create emergencies, view ambulance matches
- Operator: Accept/reject ambulance assignments, track status
- Traffic Police: Manage route segments, block/clear roads
- Provider: Update ambulance status and capabilities
- Admin: View all emergencies and audit logs
- Auth: Phone-based login with role-based access
- Real-time updates via WebSocket

**UI Framework**: This project uses **Jetpack Compose nowhere** — it is a Flutter/Dart UI project. Mixing legacy XML with Compose is strictly forbidden. All UI must be implemented in Flutter widgets.

### 2. Auth Layer (`backend/src/auth/`)
- HMAC JWT tokens, scrypt password hashing
- Role-based middleware (`requireAuth`, `requireRoles`)
- Login endpoint: `POST /api/v1/auth/login`

### 3. Priority Engine (`backend/src/emergencies/priority.ts`)
- Determines P1/P2/P3 severity from patient assessment
- Unconscious, breathing difficulty, severe bleeding → P1
- Chest pain, trauma, cardiac → P2
- Lower severity → P3

### 4. Requirement Builder (`backend/src/emergencies/priority.ts`)
- Maps emergency types to clinical capabilities (ALS, CARDIAC, TRAUMA, NEONATAL, PEDIATRIC)
- Equipment mapping (OXYGEN, DEFIB, ECG)
- Eligibility filters for ambulance status and inspection validity

### 5. Ambulance Matching (`backend/src/matching/service.ts`)
- Capability matching (all required must be present)
- Equipment matching (all must be operational)
- Geographic proximity (haversine distance)
- ETA-based scoring algorithm
- Atomic assignment with race condition protection

### 6. Database Layer (`backend/src/db/pool.ts`)
- PostgreSQL connection pool with health checks

### 7. Knowledge Graph (`graphify-out/graph.json`)
- Built with graphify. 116 nodes, 171 edges, 9 communities
- God nodes: `compilerOptions`, `express`, `postgres`, `httpError()`, `requireAuth()`, `pool`
- Communities: Auth Middleware, TypeScript Project, Database Health, API Server, Token Management, Emergency Priority, Build Scripts, Ambulance Routing

## Key Files

- `backend/src/index.ts` - Entry point, Express app setup, WebSocket server
- `backend/src/auth/middleware.ts` - Auth requirement checks and role validation
- `backend/src/auth/crypto.ts` - Password hashing (scrypt) and token issuance/verification
- `backend/src/routes/emergencies.routes.ts` - Emergency creation, matching, and detail endpoints
- `backend/src/routes/auth.routes.ts` - Login and me endpoints
- `backend/src/matching/service.ts` - Ambulance selection with haversine distance scoring
- `android_app/android/app/src/main/kotlin/com/example/ambulance_emergency_responder/MainActivity.kt` - Flutter entry point
- `android_app/lib/core/config/app_config.dart` - Runtime backend configuration
- `graphify-out/graph.json` - Knowledge graph with communities and god nodes

## Flutter App Integration

The Flutter app connects to the Node.js backend:

- **API Base**: `http://localhost:8080/api/v1` (development, via `--dart-define=API_BASE_URL=...`) or production URL (Railway HTTPS origin)
- **Authentication**: JWT token in `Authorization: Bearer <token>` header (managed via `dio` interceptor and `flutter_secure_storage`)
- **WebSocket**: Connect to `/ws` for real-time emergency lifecycle updates (derived from API base scheme: `https://` → `wss://`, `http://` → `ws://`)
- **Endpoints Used**:
  - `POST /api/v1/auth/login` - Authenticate
  - `POST /api/v1/emergencies` - Create emergency (PATIENT/ADMIN)
  - `GET /api/v1/emergencies/:id` - Get emergency details
  - `POST /api/v1/emergencies/:id/match` - Find ambulance match
  - `GET /api/v1/ambulances` - List available ambulances
  - WebSocket `/ws` - Real-time events

**Networking Library**: `dio` (Dart). The `ApiClient` in `core/network/api_client.dart` configures `Dio` with `baseUrl: AppConfig.apiUrl`. **Never** hardcode a backend URL in source — always use `AppConfig.apiUrl` which is injected via `--dart-define` at build time.

The default fallback `http://10.0.2.2:3000` is only for local Android emulator development (`10.0.2.2` maps to the host machine). Production must use the Railway HTTPS origin via `--dart-define=API_BASE_URL=https://your-app.up.railway.app`.

## Development Notes

- All demo users use password `demo1234`
- Emergency priorities: P1 (unconscious, breathing difficulty, severe bleeding), P2 (chest pain, trauma, cardiac), P3 (lower severity)
- Ambulance matching rejects vehicles without required capabilities (e.g., BLS ambulance rejected for cardiac emergency)
- Matching service uses atomic SQL transactions with UPDATE ... RETURNING to prevent race conditions
- WebSocket events stream the emergency lifecycle: EMERGENCY_CREATED → PRIORITY_DETERMINED → AMBULANCE_ASSIGNED → ...
- Flutter app uses phone-based authentication matching backend demo users

## MVVM + StateFlow + Compose Best Practices

**This project does NOT use Jetpack Compose or Android XML layouts**. It is a Flutter/Dart project. The following rules prevent legacy XML/Compose contamination:

1. **No XML layouts**: Do not add or modify `.xml` files in `android_app/android/app/res/`. All UI is Flutter widgets in `.dart` files.
2. **No Jetpack Compose**: Do not introduce `.kt` files referencing `androidx.compose.*` or `Composable` functions in the Android module. The Android `MainActivity.kt` is only a Flutter entry point.
3. **MVVM pattern via Riverpod**: The Flutter app uses Riverpod for state management, which is the project's approved MVVM equivalent:
   - View: Flutter widgets in `features/*/presentation/screens/`
   - ViewModel: `notifier`/`notifier` classes in `features/*/presentation/providers/`
   - Model: Domain entities in `domain/emergency/models/` and data models in `data/*/models/`
   - StateFlow equivalent: `StateNotifier` / `StateProvider` / `Stream` from Riverpod
4. **State management rule**: All UI state must flow through Riverpod providers. No `setState`, no `StatefulWidget` internal state, no `MutableLiveData`/`StateFlow` from Android — use Riverpod `StateNotifierProvider`, `StateProvider`, or `StreamProvider`.
5. **View models are pure**: View model notifiers must not reference Flutter `BuildContext`, `Widget`, or any UI framework types. They produce plain state that the UI reads via `ref.watch`.
6. **UI reads state, never mutates it**: Call `ref.read` only in event handlers (onTap, onChanged, etc.). Never `ref.read` in build methods — prefer `ref.watch` or `context.read`.
7. **Composition order**: When building screens, follow: `build()` → `ref.watch()` for read-only state → `ref.read()` for event handlers → no imperative UI mutations.

## Forbidden: Mixing Legacy XML with Compose

- ❌ Do NOT add `androidx.lifecycle` or `androidx.compose` dependencies
- ❌ Do NOT create or modify `.xml` layout files
- ❌ Do NOT add `Composable` functions or `setContent` blocks
- ❌ Do NOT use `ViewBinding`, `Fragment`, `Activity` UI logic
- ❌ Do NOT mix `FlutterView` with native Android UI components beyond the Flutter embedding

Violations will be flagged during code review and `./gradlew assembleDebug` verification will fail.

## Mandatory Verification Step

**After every code edit, you MUST run `./gradlew assembleDebug`** (from the project root `/secondary/Ambulance_Emergency Responder/clean-project/`) to verify the Flutter build succeeds. This is the final verification that:

- Dart code compiles without errors
- No `.xml` or Compose violations were introduced
- The Android APK builds successfully with all changes
- The `AppConfig` and `--dart-define` injection still works

If the build fails, fix the issue before considering the edit complete. This step is non-negotiable and must follow every file edit.

## Attribution

Co-Authored-By: Claude Code <noreply@anthropic.com>

🤖 Generated with [Claude Code](https://claude.com/claude-code)