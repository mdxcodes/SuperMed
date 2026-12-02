# First API Endpoints

## Auth
POST /api/v1/auth/login
POST /api/v1/auth/refresh
POST /api/v1/auth/logout

## Patient/Emergency
POST /api/v1/emergencies
GET /api/v1/emergencies/:id
POST /api/v1/emergencies/:id/cancel
GET /api/v1/emergencies/:id/timeline

## Matching/Dispatch
POST /api/v1/emergencies/:id/match
POST /api/v1/emergencies/:id/assign
GET /api/v1/emergencies/:id/candidates
POST /api/v1/emergencies/:id/escalate

## Operator
POST /api/v1/assignments/:id/accept
POST /api/v1/emergencies/:id/arrived
POST /api/v1/emergencies/:id/patient-onboard
POST /api/v1/emergencies/:id/hospital-arrived
POST /api/v1/ambulances/:id/location

## Traffic
GET /api/v1/traffic/tasks
POST /api/v1/route-segments/:id/prepare
POST /api/v1/route-segments/:id/clear
POST /api/v1/route-segments/:id/block
POST /api/v1/route-segments/:id/reroute-request

## Provider/Admin
GET /api/v1/ambulances
POST /api/v1/ambulances
GET /api/v1/ambulances/:id
PATCH /api/v1/ambulances/:id
GET /api/v1/ambulances/:id/equipment
POST /api/v1/ambulances/:id/inspections
GET /api/v1/admin/emergencies
GET /api/v1/admin/audit
