import { pool } from '../db/pool';

export type RequirementProfile = { capabilities: string[]; equipment: string[] };

export type Candidate = {
  ambulanceId: string;
  registrationNumber: string;
  operatorId: string | null;
  etaSeconds: number;
  distanceKm: number;
  capabilityMatch: number;
  equipmentMatch: number;
  score: number;
  reasons: string[];
};

export async function findBestAmbulance(required: RequirementProfile, pickupLat: number, pickupLng: number): Promise<Candidate[]> {
  const result = await pool.query(`
    WITH req_caps AS (SELECT id, code FROM capabilities WHERE code = ANY($1::text[])),
         req_equip AS (SELECT id, code FROM equipment_catalog WHERE code = ANY($2::text[])),
         req_counts AS (
           SELECT (SELECT count(*) FROM req_caps)::int AS cap_total,
                  (SELECT count(*) FROM req_equip)::int AS equip_total
         ),
         eligible AS (
           SELECT a.id, a.registration_number,
                  MIN(aoa.operator_id) FILTER (WHERE aoa.active) AS operator_id,
                  a.latitude, a.longitude,
                  rc.cap_total, rc.equip_total,
                  COUNT(DISTINCT req_caps.id)::int AS cap_matched,
                  COUNT(DISTINCT req_equip.id)::int AS equip_matched
           FROM ambulances a
           CROSS JOIN req_counts rc
           LEFT JOIN ambulance_capabilities ac ON ac.ambulance_id = a.id
           LEFT JOIN req_caps ON req_caps.id = ac.capability_id
           LEFT JOIN ambulance_equipment ae ON ae.ambulance_id = a.id AND ae.status = 'OPERATIONAL' AND ae.quantity > 0
           LEFT JOIN req_equip ON req_equip.id = ae.equipment_id
           LEFT JOIN ambulance_operator_assignments aoa ON aoa.ambulance_id = a.id AND aoa.active = TRUE
           WHERE a.status = 'AVAILABLE'
             AND (a.inspection_valid_until IS NULL OR a.inspection_valid_until > now())
           GROUP BY a.id, a.registration_number, a.latitude, a.longitude, rc.cap_total, rc.equip_total
         )
    SELECT *,
      CASE WHEN cap_total = 0 THEN 1.0 ELSE cap_matched::numeric / cap_total END AS capability_match,
      CASE WHEN equip_total = 0 THEN 1.0 ELSE equip_matched::numeric / equip_total END AS equipment_match
    FROM eligible
    WHERE cap_matched = cap_total AND equip_matched = equip_total
  `, [required.capabilities, required.equipment]);

  const scored: Candidate[] = result.rows.map((r) => {
    const distanceKm = haversineKm(pickupLat, pickupLng, Number(r.latitude), Number(r.longitude));
    const etaSeconds = Math.max(60, Math.round(distanceKm * 180));
    const score = 0.60 * 100 + 0.25 * (1 / Math.max(1, etaSeconds)) * 1000 + 0.15 * (1 / Math.max(0.1, distanceKm)) * 10;
    return {
      ambulanceId: r.id,
      registrationNumber: r.registration_number,
      operatorId: r.operator_id,
      etaSeconds,
      distanceKm: Number(distanceKm.toFixed(2)),
      capabilityMatch: Number(r.capability_match),
      equipmentMatch: Number(r.equipment_match),
      score,
      reasons: [
        'All required clinical capabilities present',
        'All required equipment operational and present',
        'Inspection valid',
        `ETA approx ${etaSeconds}s`,
      ],
    };
  });
  scored.sort((a,b) => b.score - a.score || a.etaSeconds - b.etaSeconds || a.registrationNumber.localeCompare(b.registrationNumber));
  return scored;
}

function haversineKm(lat1:number, lon1:number, lat2:number, lon2:number):number {
  const R=6371;
  const dLat=(lat2-lat1)*Math.PI/180;
  const dLon=(lon2-lon1)*Math.PI/180;
  const a=Math.sin(dLat/2)**2+Math.cos(lat1*Math.PI/180)*Math.cos(lat2*Math.PI/180)*Math.sin(dLon/2)**2;
  return 2*R*Math.asin(Math.sqrt(a));
}
