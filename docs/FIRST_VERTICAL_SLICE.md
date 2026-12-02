# First Vertical Slice

## Scenario
Critical cardiac emergency with two ambulances:
- Nearer ambulance: BLS, missing cardiac capability → reject.
- Slightly farther ambulance: ALS + cardiac + defibrillator + ECG + oxygen → select.

## Flow
1. Patient creates emergency.
2. Backend validates request.
3. Priority engine returns P1.
4. Requirement builder returns ALS/CARDIAC/OXYGEN/DEFIB/ECG.
5. Matching service filters and ranks ambulances.
6. Assignment is atomically reserved.
7. Operator accepts.
8. Route service creates three simulated route segments.
9. Traffic officer receives segment task.
10. Officer clears segment.
11. Operator receives clearance event.
12. Patient onboard.
13. Simulated blockage triggers reroute.
14. Hospital arrival completes emergency.
15. Timeline and audit events remain queryable.
