"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = require("express");
const zod_1 = require("zod");
const pool_1 = require("../db/pool");
const http_1 = require("../shared/http");
const middleware_1 = require("../auth/middleware");
const priority_1 = require("../emergencies/priority");
const service_1 = require("../matching/service");
const router = (0, express_1.Router)();
router.use(middleware_1.requireAuth);
const createSchema = zod_1.z.object({
    emergencyType: zod_1.z.string().min(2).max(64),
    pickupLat: zod_1.z.number().gte(-90).lte(90),
    pickupLng: zod_1.z.number().gte(-180).lte(180),
    pickupLabel: zod_1.z.string().max(250).optional(),
    hospitalId: zod_1.z.string().uuid().optional(),
    assessment: zod_1.z.record(zod_1.z.any()).default({}),
});
router.post('/', (0, middleware_1.requireRoles)('PATIENT', 'ADMIN'), (0, http_1.asyncHandler)(async (req, res) => {
    const input = createSchema.parse(req.body);
    const patientId = req.user.role === 'PATIENT' ? req.user.id : req.body.patientId;
    if (!patientId)
        throw (0, http_1.httpError)(400, 'patientId is required for admin-created emergencies', 'PATIENT_REQUIRED');
    const parsedAssessment = input.assessment;
    const priority = (0, priority_1.determinePriority)({ emergencyType: input.emergencyType, assessment: parsedAssessment });
    const required = (0, priority_1.requirementsForEmergency)({ emergencyType: input.emergencyType, assessment: parsedAssessment });
    const client = await pool_1.pool.connect();
    try {
        await client.query('BEGIN');
        const exists = await client.query(`SELECT 1 FROM patients WHERE user_id=$1`, [patientId]);
        if (!exists.rowCount)
            throw (0, http_1.httpError)(400, 'Patient record not found', 'PATIENT_NOT_FOUND');
        const e = await client.query(`INSERT INTO emergencies(patient_id,emergency_type,priority,status,pickup_lat,pickup_lng,pickup_label,hospital_id,required_capabilities,patient_assessment) VALUES($1,$2,$3,'AMBULANCE_MATCHING',$4,$5,$6,$7,$8::jsonb,$9::jsonb) RETURNING *`, [patientId, input.emergencyType, priority.priority, input.pickupLat, input.pickupLng, input.pickupLabel, input.hospitalId ?? null, JSON.stringify(required), JSON.stringify(parsedAssessment)]);
        const emergency = e.rows[0];
        await client.query(`INSERT INTO emergency_events(emergency_id,event_type,actor_user_id,payload) VALUES($1,'EMERGENCY_CREATED',$2,$3::jsonb),($1,'PRIORITY_DETERMINED',$2,$4::jsonb)`, [emergency.id, req.user.id, JSON.stringify({ priority: priority.priority, reasons: priority.reasons }), JSON.stringify({ requiredCapabilities: required.capabilities, requiredEquipment: required.equipment })]);
        await client.query('COMMIT');
        res.status(201).json({ emergency, priority, requiredCapabilities: required.capabilities, requiredEquipment: required.equipment });
    }
    catch (err) {
        await client.query('ROLLBACK');
        throw err;
    }
    finally {
        client.release();
    }
}));
router.post('/:id/match', (0, middleware_1.requireRoles)('PATIENT', 'ADMIN'), (0, http_1.asyncHandler)(async (req, res, next) => {
    const id = req.params.id;
    const e = (await pool_1.pool.query(`SELECT * FROM emergencies WHERE id=$1`, [id])).rows[0];
    if (!e)
        throw (0, http_1.httpError)(404, 'Emergency not found', 'EMERGENCY_NOT_FOUND');
    const required = (e.required_capabilities && typeof e.required_capabilities === 'object' && !Array.isArray(e.required_capabilities))
        ? e.required_capabilities
        : { capabilities: [], equipment: [] };
    const candidates = await (0, service_1.findBestAmbulance)(required, Number(e.pickup_lat), Number(e.pickup_lng));
    if (!candidates.length) {
        await pool_1.pool.query(`UPDATE emergencies SET status='NO_AMBULANCE_AVAILABLE',updated_at=now() WHERE id=$1`, [id]);
        await pool_1.pool.query(`INSERT INTO emergency_events(emergency_id,event_type,actor_user_id,payload) VALUES($1,'NO_AMBULANCE_AVAILABLE',$2,'{}')`, [id, req.user.id]);
        return res.status(409).json({ code: 'NO_AMBULANCE_AVAILABLE', candidates: [] });
    }
    const best = candidates[0];
    const client = await pool_1.pool.connect();
    try {
        await client.query('BEGIN');
        const lock = await client.query(`UPDATE ambulances SET status='ASSIGNED',updated_at=now() WHERE id=$1 AND status='AVAILABLE' RETURNING id`, [best.ambulanceId]);
        if (!lock.rowCount) {
            await client.query('ROLLBACK');
            return res.status(409).json({ code: 'AMBULANCE_RACE_LOST', message: 'Selected ambulance was assigned to another emergency' });
        }
        const assignment = (await client.query(`INSERT INTO emergency_assignments(emergency_id,ambulance_id,operator_id,selection_score,selection_reasons) VALUES($1,$2,$3,$4,$5::jsonb) RETURNING *`, [id, best.ambulanceId, best.operatorId, best.score, JSON.stringify(best.reasons)])).rows[0];
        const updated = (await client.query(`UPDATE emergencies SET status='AMBULANCE_ASSIGNED',updated_at=now() WHERE id=$1 RETURNING *`, [id])).rows[0];
        await client.query(`INSERT INTO emergency_events(emergency_id,event_type,actor_user_id,payload) VALUES($1,'AMBULANCE_ASSIGNED',$2,$3::jsonb)`, [id, req.user.id, JSON.stringify({ ambulanceId: best.ambulanceId, score: best.score, reasons: best.reasons })]);
        await client.query('COMMIT');
        res.json({ emergency: updated, assignment, recommendation: best, alternatives: candidates.slice(1, 4) });
    }
    catch (err) {
        await client.query('ROLLBACK');
        throw err;
    }
    finally {
        client.release();
    }
}));
router.get('/:id', (0, http_1.asyncHandler)(async (req, res) => {
    const e = (await pool_1.pool.query(`SELECT * FROM emergencies WHERE id=$1`, [req.params.id])).rows[0];
    if (!e)
        throw (0, http_1.httpError)(404, 'Emergency not found', 'EMERGENCY_NOT_FOUND');
    const events = (await pool_1.pool.query(`SELECT * FROM emergency_events WHERE emergency_id=$1 ORDER BY created_at ASC`, [req.params.id])).rows;
    const assignments = (await pool_1.pool.query(`SELECT ea.*,a.registration_number,a.ambulance_class FROM emergency_assignments ea JOIN ambulances a ON a.id=ea.ambulance_id WHERE ea.emergency_id=$1 ORDER BY ea.assigned_at DESC`, [req.params.id])).rows;
    res.json({ emergency: e, events, assignments });
}));
exports.default = router;
