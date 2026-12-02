# SuperMed - Emergency Response & Traffic Clearance

Emergency-response and traffic-clearance platform for five mobile roles:
**Patient**, **Ambulance Operator** and **Traffic Police**.

A patient raises an emergency; an ambulance operator is dispatched with an
ordered multi-segment corridor to the patient and then the hospital; traffic
police hold or release signalised junctions along the corridor to keep it clear,
including manual override for unassigned tasks. Position and corridor state are
shared live over WebSocket.

> **Prototype notice.** Junction signal states, corridor activation and route
> progression are *simulated* for demonstration. This application does not control
> real traffic infrastructure and performs no real navigation. All junctions,
> corridors, users and emergencies are fictional.

## Roles

- **Patient** — raises an emergency and watches the responding ambulance.
- **Ambulance Operator** — assigned a pickup corridor, traverses its segments,
  reports live position, and hands off to the hospital leg.
- **Traffic Police** — patrol their junctions, hold/release corridor signals,
  and can be manually assigned unassigned tasks.

## Demo scenario

A deterministic, idempotent seed (`backend/prisma/seed-demo.ts`) provisions a
3-device demo:

- Junctions: Palasia, MG Road, Station Road.
- Ambulance `AMB-001` (ALS).
- One demo patient, one ambulance operator, and two traffic officers
  (TP-1001, TP-1002).
- One active emergency (`AMBULANCE_ASSIGNED`, `EN_ROUTE_TO_PATIENT`) with an
  ordered 3-segment pickup corridor split between the two officers.

Demo-mode builds additionally inject a simulated GPS track over the Indore
pickup corridor (`Palasia Chowk` → hospital) so the operator app advances
without manual location fixes.

## Layout

| Path | Purpose |
| --- | --- |
| `backend/` | Node.js + Express + TypeScript API (Prisma) |
| `lib/` | Flutter application (Riverpod, Dio, GoRouter) |
