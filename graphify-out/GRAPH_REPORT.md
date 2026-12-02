# Graph Report - clean-project  (2026-11-30)

## Corpus Check
- cluster-only mode — file stats not available

## Summary
- 116 nodes · 171 edges · 9 communities
- Extraction: 98% EXTRACTED · 2% INFERRED · 0% AMBIGUOUS · INFERRED: 3 edges (avg confidence: 0.85)
- Token cost: 15,230 input · 2,002 output

## Community Hubs (Navigation)
- Auth Middleware
- TypeScript Project
- Database Health
- API Server
- TypeScript Config
- Token Management
- Emergency Priority
- Build Scripts
- Ambulance Routing

## God Nodes (most connected - your core abstractions)
1. `compilerOptions` - 9 edges
2. `express` - 8 edges
3. `postgres` - 8 edges
4. `httpError()` - 7 edges
5. `requireAuth()` - 6 edges
6. `pool` - 6 edges
7. `zod` - 5 edges
8. `healthcheck` - 5 edges
9. `scripts` - 5 edges
10. `asyncHandler()` - 4 edges

## Surprising Connections (you probably didn't know these)
- `requireAuth()` --calls--> `verifyToken()`  [EXTRACTED]
  backend/src/auth/middleware.ts → backend/src/auth/crypto.ts
- `requireAuth()` --calls--> `httpError()`  [EXTRACTED]
  backend/src/auth/middleware.ts → backend/src/shared/http.ts
- `requireRoles()` --calls--> `httpError()`  [EXTRACTED]
  backend/src/auth/middleware.ts → backend/src/shared/http.ts

## Import Cycles
- None detected.

## Communities (9 total, 0 thin omitted)

### Community 0 - "Auth Middleware"
Cohesion: 0.17
Nodes (16): verifyToken(), AuthUser, Express, Request, requireAuth(), requireRoles(), loginSchema, pool (+8 more)

### Community 1 - "TypeScript Project"
Cohesion: 0.14
Nodes (19): devDependencies, tsx@^4.16.2, @types/cors@^2.8.17, @types/express@^5.0.0, @types/node@^22.0.0, @types/pg@^8.11.6, @types/ws@^8.5.12, typescript@^5.5.4 (+11 more)

### Community 2 - "Database Health"
Cohesion: 0.11
Nodes (18): POSTGRES_DB, POSTGRES_PASSWORD, POSTGRES_USER, interval, retries, test, timeout, container_name (+10 more)

### Community 3 - "API Server"
Cohesion: 0.12
Nodes (15): dependencies, cors@^2.8.5, dotenv@^16.4.5, express@^4.19.2, pg@^8.12.0, ws@^8.18.0, zod@^3.23.8, router (+7 more)

### Community 4 - "TypeScript Config"
Cohesion: 0.18
Nodes (10): compilerOptions, esModuleInterop, module, moduleResolution, outDir, rootDir, skipLibCheck, strict (+2 more)

### Community 5 - "Token Management"
Cohesion: 0.29
Nodes (3): Claims, issueToken(), verifyPassword()

### Community 6 - "Emergency Priority"
Cohesion: 0.33
Nodes (3): EmergencyInput, PriorityResult, RequirementProfile

### Community 7 - "Build Scripts"
Cohesion: 0.40
Nodes (5): scripts, build, dev, start, test

### Community 8 - "Ambulance Routing"
Cohesion: 0.50
Nodes (4): Candidate, findBestAmbulance(), haversineKm(), RequirementProfile

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `express` connect `Auth Middleware` to `TypeScript Project`, `API Server`?**
  _High betweenness centrality (0.119) - this node is a cross-community bridge._
- **Should `TypeScript Project` be split into smaller, more focused modules?**
  _Cohesion score 0.14210526315789473 - nodes in this community are weakly interconnected._
- **Why does `zod` connect `Auth Middleware` to `TypeScript Project`, `API Server`?**
  _High betweenness centrality (0.062) - this node is a cross-community bridge._
- **Should `Database Health` be split into smaller, more focused modules?**
  _Cohesion score 0.10526315789473684 - nodes in this community are weakly interconnected._
- **Should `API Server` be split into smaller, more focused modules?**
  _Cohesion score 0.11764705882352941 - nodes in this community are weakly interconnected._