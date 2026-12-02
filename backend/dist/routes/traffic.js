"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = require("express");
const pool_1 = require("../db/pool");
const http_1 = require("../shared/http");
const middleware_1 = require("../auth/middleware");
const router = (0, express_1.Router)();
router.use(middleware_1.requireAuth);
// --- Traffic Task Management Routes ---
/**
 * GET /traffic/tasks
 * Get all active traffic clearance tasks for the authenticated traffic police officer
 */
router.get('/tasks', (0, http_1.asyncHandler)(async (req, res) => {
    const userId = req.user.id;
    // Get tasks assigned to this traffic police officer
    const tasksResult = await pool_1.pool.query(`
    SELECT
      ct.id,
      ct.route_segment_id,
      ct.emergency_id,
      ct.task_status,
      ct.assignment_method,
      ct.created_at,
      ct.notified_at,
      ct.prepared_at,
      ct.cleared_at,
      ct.passed_at,
      ct.blockage_reason,
      ct.blockage_reason_label,
      ct.blockage_notes,
      ct.ambulance_eta_minutes,
      ct.ambulance_approach_time,
      rs.sequence_order as sequence_number,
      rs.name as road_segment_name,
      rs.route_phase,
      rs.status as segment_status,
      rs.start_lat,
      rs.start_lng,
      rs.end_lat,
      rs.end_lng,
      COALESCE(j.id, '') as junction_id,
      j.name as junction_name,
      j.description as junction_description,
      j.latitude as junction_latitude,
      j.longitude as junction_longitude,
      j.approach_directions,
      j.signal_state,
      e.type as emergency_type,
      e.priority as emergency_priority
    FROM clearance_tasks ct
    JOIN route_segments rs ON ct.route_segment_id = rs.id
    LEFT JOIN junctions j ON rs.junction_id = j.id
    JOIN emergencies e ON ct.emergency_id = e.id
    WHERE ct.assigned_officer_id = $1
      AND ct.task_status IN ('PENDING', 'PREPARING', 'BLOCKED')
    ORDER BY rs.sequence_order ASC
  `, [userId]);
    const tasks = tasksResult.rows.map(row => ({
        id: row.id,
        routeSegmentId: row.route_segment_id,
        emergencyId: row.emergency_id,
        taskStatus: row.task_status,
        assignmentMethod: row.assignment_method,
        createdAt: row.created_at,
        notifiedAt: row.notified_at,
        preparedAt: row.prepared_at,
        clearedAt: row.cleared_at,
        passedAt: row.passed_at,
        blockageReason: row.blockage_reason,
        blockageReasonLabel: row.blockage_reason_label,
        blockageNotes: row.blockage_notes,
        ambulanceEtaMinutes: row.ambulance_eta_minutes,
        ambulanceApproachTime: row.ambulance_approach_time,
        sequenceNumber: row.sequence_number,
        roadSegmentName: row.road_segment_name,
        routePhase: row.route_phase,
        segmentStatus: row.segment_status,
        startLat: parseFloat(row.start_lat),
        startLng: parseFloat(row.start_lng),
        endLat: parseFloat(row.end_lat),
        endLng: parseFloat(row.end_lng),
        junction: row.junction_id ? {
            id: row.junction_id,
            name: row.junction_name,
            description: row.junction_description,
            latitude: row.junction_latitude ? parseFloat(row.junction_latitude) : null,
            longitude: row.junction_longitude ? parseFloat(row.junction_longitude) : null,
            approachDirections: row.approach_directions || [],
            signalState: row.signal_state
        } : null,
        emergencyType: row.emergency_type,
        emergencyPriority: row.emergency_priority
    }));
    res.json({ tasks });
}));
/**
 * GET /traffic/junctions
 * Get all traffic junctions
 */
router.get('/junctions', (0, http_1.asyncHandler)(async (req, res) => {
    const result = await pool_1.pool.query(`
    SELECT
      id,
      name,
      description,
      latitude,
      longitude,
      approach_directions as "approachDirections",
      signal_state as "signalState",
      is_active as "isActive",
      created_at as "createdAt",
      updated_at as "updatedAt"
    FROM junctions
    WHERE is_active = true
    ORDER BY name ASC
  `);
    const junctions = result.rows.map(row => ({
        id: row.id,
        name: row.name,
        description: row.description,
        latitude: row.latitude ? parseFloat(row.latitude) : null,
        longitude: row.longitude ? parseFloat(row.longitude) : null,
        approachDirections: row.approach_directions || [],
        signalState: row.signal_state,
        isActive: row.is_active,
        createdAt: row.created_at,
        updatedAt: row.updated_at
    }));
    res.json({ junctions });
}));
/**
 * POST /route-segments/:id/prepare
 * Mark a route segment as preparing for clearance
 */
router.post('/route-segments/:id/prepare', (0, middleware_1.requireRoles)('TRAFFIC_POLICE'), (0, http_1.asyncHandler)(async (req, res) => {
    const segmentId = req.params.id;
    const userId = req.user.id;
    const result = await pool_1.pool.query(`
    UPDATE route_segments
    SET status = 'PREPARING', updated_at = NOW()
    WHERE id = $1 AND status = 'ACTIVE'
    RETURNING id, name, status
  `, [segmentId]);
    if (result.rowCount === 0) {
        throw (0, http_1.httpError)(404, 'Route segment not found or not in active state');
    }
    // Update associated clearance task
    await pool_1.pool.query(`
    UPDATE clearance_tasks
    SET task_status = 'PREPARING', prepared_at = NOW(), updated_at = NOW()
    WHERE route_segment_id = $1 AND task_status = 'PENDING'
  `, [segmentId]);
    // Log the event
    await pool_1.pool.query(`
    INSERT INTO clearance_task_events (clearance_task_id, event_type, actor_id, actor_role, actor_name, created_at)
    SELECT ct.id, 'PREPARING', $2, $3, $1, NOW()
    FROM clearance_tasks ct
    JOIN users u ON u.id = $2
    WHERE ct.route_segment_id = $1
  `, [segmentId, userId, req.user.role]);
    res.json({
        segment: result.rows[0],
        message: 'Segment marked as preparing'
    });
}));
/**
 * POST /route-segments/:id/clear
 * Mark a route segment as cleared
 */
router.post('/route-segments/:id/clear', (0, middleware_1.requireRoles)('TRAFFIC_POLICE'), (0, http_1.asyncHandler)(async (req, res) => {
    const segmentId = req.params.id;
    const userId = req.user.id;
    const result = await pool_1.pool.query(`
    UPDATE route_segments
    SET status = 'CLEARED', updated_at = NOW()
    WHERE id = $1 AND status IN ('ACTIVE', 'PREPARING')
    RETURNING id, name, status
  `, [segmentId]);
    if (result.rowCount === 0) {
        throw (0, http_1.httpError)(404, 'Route segment not found or not in clearing state');
    }
    // Update associated clearance task
    await pool_1.pool.query(`
    UPDATE clearance_tasks
    SET task_status = 'CLEARED', cleared_at = NOW(), updated_at = NOW()
    WHERE route_segment_id = $1
  `, [segmentId]);
    res.json({
        segment: result.rows[0],
        message: 'Segment cleared'
    });
}));
/**
 * POST /route-segments/:id/block
 * Mark a route segment as blocked
 */
router.post('/route-segments/:id/block', (0, middleware_1.requireRoles)('TRAFFIC_POLICE'), (0, http_1.asyncHandler)(async (req, res) => {
    const segmentId = req.params.id;
    const userId = req.user.id;
    const { reason, notes } = req.body;
    const result = await pool_1.pool.query(`
    UPDATE route_segments
    SET status = 'BLOCKED', updated_at = NOW()
    WHERE id = $1 AND status IN ('ACTIVE', 'PREPARING', 'CLEARED')
    RETURNING id, name, status
  `, [segmentId]);
    if (result.rowCount === 0) {
        throw (0, http_1.httpError)(404, 'Route segment not found or already blocked');
    }
    // Update associated clearance task
    await pool_1.pool.query(`
    UPDATE clearance_tasks
    SET task_status = 'BLOCKED', blockage_reason = $2, blockage_notes = $3, updated_at = NOW()
    WHERE route_segment_id = $1
  `, [segmentId, reason || null, notes || null]);
    res.json({
        segment: result.rows[0],
        message: 'Segment blocked'
    });
}));
/**
 * GET /traffic/overview
 * Get traffic overview summary
 */
router.get('/overview', (0, middleware_1.requireRoles)('TRAFFIC_POLICE'), (0, http_1.asyncHandler)(async (req, res) => {
    const userId = req.user.id;
    // Get task counts by status
    const countsResult = await pool_1.pool.query(`
    SELECT ct.task_status, COUNT(*) as count
    FROM clearance_tasks ct
    JOIN route_segments rs ON ct.route_segment_id = rs.id
    WHERE ct.assigned_officer_id = $1
      AND ct.task_status IN ('PENDING', 'PREPARING', 'BLOCKED', 'CLEARED')
    GROUP BY ct.task_status
  `, [userId]);
    const taskCounts = {
        pending: 0,
        preparing: 0,
        blocked: 0,
        cleared: 0,
    };
    for (const row of countsResult.rows) {
        const status = row.task_status.toLowerCase();
        if (status in taskCounts) {
            taskCounts[status] = parseInt(row.count);
        }
    }
    // Get upcoming segments
    const upcomingResult = await pool_1.pool.query(`
    SELECT
      rs.sequence_order,
      rs.name,
      j.name as junction_name,
      j.latitude as junction_latitude,
      j.longitude as junction_longitude,
      ct.task_status
    FROM route_segments rs
    LEFT JOIN junctions j ON rs.junction_id = j.id
    JOIN clearance_tasks ct ON ct.route_segment_id = rs.id
    WHERE ct.assigned_officer_id = $1
      AND ct.task_status IN ('PENDING', 'PREPARING')
    ORDER BY rs.sequence_order ASC
    LIMIT 5
  `, [userId]);
    res.json({
        taskCounts,
        upcomingSegments: upcomingResult.rows.map(row => ({
            sequenceOrder: row.sequence_order,
            name: row.name,
            junctionName: row.junction_name,
            junctionLat: row.junction_latitude ? parseFloat(row.junction_latitude) : null,
            junctionLng: row.junction_longitude ? parseFloat(row.junction_longitude) : null,
            taskStatus: row.task_status
        }))
    });
}));
exports.default = router;
