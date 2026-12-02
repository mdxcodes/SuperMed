import { Router } from 'express';
import { z } from 'zod';
import { pool } from '../db/pool';
import { asyncHandler, httpError } from '../shared/http';
import { requireAuth, requireRoles } from '../auth/middleware';
import { determinePriority, requirementsForEmergency } from '../emergencies/priority';
import { findBestAmbulance } from '../matching/service';

const router=Router();
router.use(requireAuth);

const createSchema=z.object({
  emergencyType:z.string().min(2).max(64),
  pickupLat:z.number().gte(-90).lte(90),
  pickupLng:z.number().gte(-180).lte(180),
  pickupLabel:z.string().max(250).optional(),
  hospitalId:z.string().uuid().optional(),
  assessment:z.record(z.any()).default({}),
});

router.post('/', requireRoles('PATIENT','ADMIN'), asyncHandler(async(req,res)=>{
  const input=createSchema.parse(req.body);
  const patientId=req.user!.role==='PATIENT' ? req.user!.id : req.body.patientId;
  if (!patientId) throw httpError(400,'patientId is required for admin-created emergencies','PATIENT_REQUIRED');
  const parsedAssessment=input.assessment as Record<string, any>;
  const priority=determinePriority({ emergencyType:input.emergencyType, assessment:parsedAssessment });
  const required=requirementsForEmergency({ emergencyType:input.emergencyType, assessment:parsedAssessment });
  const client=await pool.connect();
  try {
    await client.query('BEGIN');
    const exists=await client.query(`SELECT 1 FROM patients WHERE user_id=$1`,[patientId]);
    if(!exists.rowCount) throw httpError(400,'Patient record not found','PATIENT_NOT_FOUND');
    const e=await client.query(`INSERT INTO emergencies(patient_id,emergency_type,priority,status,pickup_lat,pickup_lng,pickup_label,hospital_id,required_capabilities,patient_assessment) VALUES($1,$2,$3,'AMBULANCE_MATCHING',$4,$5,$6,$7,$8::jsonb,$9::jsonb) RETURNING *`,[patientId,input.emergencyType,priority.priority,input.pickupLat,input.pickupLng,input.pickupLabel,input.hospitalId ?? null,JSON.stringify(required),JSON.stringify(parsedAssessment)]);
    const emergency=e.rows[0];
    await client.query(`INSERT INTO emergency_events(emergency_id,event_type,actor_user_id,payload) VALUES($1,'EMERGENCY_CREATED',$2,$3::jsonb),($1,'PRIORITY_DETERMINED',$2,$4::jsonb)`,[emergency.id,req.user!.id,JSON.stringify({priority:priority.priority,reasons:priority.reasons}),JSON.stringify({requiredCapabilities:required.capabilities, requiredEquipment:required.equipment})]);
    await client.query('COMMIT');
    res.status(201).json({ emergency, priority, requiredCapabilities:required.capabilities, requiredEquipment:required.equipment });
  } catch(err){ await client.query('ROLLBACK'); throw err; } finally { client.release(); }
}));

router.post('/:id/match', requireRoles('PATIENT','ADMIN'), asyncHandler(async(req,res,next)=>{
  const id=req.params.id;
  const e=(await pool.query(`SELECT * FROM emergencies WHERE id=$1`,[id])).rows[0];
  if(!e) throw httpError(404,'Emergency not found','EMERGENCY_NOT_FOUND');
  const required = (e.required_capabilities && typeof e.required_capabilities === 'object' && !Array.isArray(e.required_capabilities))
    ? e.required_capabilities as { capabilities: string[]; equipment: string[] }
    : { capabilities: [], equipment: [] };
  const candidates=await findBestAmbulance(required,Number(e.pickup_lat),Number(e.pickup_lng));
  if(!candidates.length){
    await pool.query(`UPDATE emergencies SET status='NO_AMBULANCE_AVAILABLE',updated_at=now() WHERE id=$1`,[id]);
    await pool.query(`INSERT INTO emergency_events(emergency_id,event_type,actor_user_id,payload) VALUES($1,'NO_AMBULANCE_AVAILABLE',$2,'{}')`,[id,req.user!.id]);
    return res.status(409).json({code:'NO_AMBULANCE_AVAILABLE',candidates:[]});
  }
  const best=candidates[0];
  const client=await pool.connect();
  try{
    await client.query('BEGIN');
    const lock=await client.query(`UPDATE ambulances SET status='ASSIGNED',updated_at=now() WHERE id=$1 AND status='AVAILABLE' RETURNING id`,[best.ambulanceId]);
    if(!lock.rowCount){ await client.query('ROLLBACK'); return res.status(409).json({code:'AMBULANCE_RACE_LOST',message:'Selected ambulance was assigned to another emergency'}); }
    const assignment=(await client.query(`INSERT INTO emergency_assignments(emergency_id,ambulance_id,operator_id,selection_score,selection_reasons) VALUES($1,$2,$3,$4,$5::jsonb) RETURNING *`,[id,best.ambulanceId,best.operatorId,best.score,JSON.stringify(best.reasons)])).rows[0];
    const updated=(await client.query(`UPDATE emergencies SET status='AMBULANCE_ASSIGNED',updated_at=now() WHERE id=$1 RETURNING *`,[id])).rows[0];
    await client.query(`INSERT INTO emergency_events(emergency_id,event_type,actor_user_id,payload) VALUES($1,'AMBULANCE_ASSIGNED',$2,$3::jsonb)`,[id,req.user!.id,JSON.stringify({ambulanceId:best.ambulanceId,score:best.score,reasons:best.reasons})]);
    await client.query('COMMIT');
    res.json({emergency:updated,assignment,recommendation:best,alternatives:candidates.slice(1,4)});
  } catch(err){await client.query('ROLLBACK'); throw err;} finally{client.release();}
}));

router.get('/:id', asyncHandler(async(req,res)=>{
  const e=(await pool.query(`SELECT * FROM emergencies WHERE id=$1`,[req.params.id])).rows[0];
  if(!e) throw httpError(404,'Emergency not found','EMERGENCY_NOT_FOUND');
  const events=(await pool.query(`SELECT * FROM emergency_events WHERE emergency_id=$1 ORDER BY created_at ASC`,[req.params.id])).rows;
  const assignments=(await pool.query(`SELECT ea.*,a.registration_number,a.ambulance_class FROM emergency_assignments ea JOIN ambulances a ON a.id=ea.ambulance_id WHERE ea.emergency_id=$1 ORDER BY ea.assigned_at DESC`,[req.params.id])).rows;
  res.json({emergency:e,events,assignments});
}));

export default router;
