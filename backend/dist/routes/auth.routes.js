"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = require("express");
const zod_1 = require("zod");
const pool_1 = require("../db/pool");
const http_1 = require("../shared/http");
const crypto_1 = require("../auth/crypto");
const middleware_1 = require("../auth/middleware");
const router = (0, express_1.Router)();
const loginSchema = zod_1.z.object({
    phone: zod_1.z.string().min(7).max(32),
    password: zod_1.z.string().min(1).max(128),
});
router.post('/login', (0, http_1.asyncHandler)(async (req, res) => {
    const input = loginSchema.parse(req.body);
    const result = await pool_1.pool.query(`SELECT id, role, status, full_name, phone, email, password_hash FROM users WHERE phone = $1 LIMIT 1`, [input.phone]);
    const user = result.rows[0];
    if (!user || user.status !== 'ACTIVE' || !(0, crypto_1.verifyPassword)(input.password, user.password_hash)) {
        throw (0, http_1.httpError)(401, 'Invalid credentials', 'INVALID_CREDENTIALS');
    }
    const token = (0, crypto_1.issueToken)({ sub: user.id, role: user.role, exp: Math.floor(Date.now() / 1000) + 60 * 60 * 12 });
    res.json({ token, user: { id: user.id, role: user.role, fullName: user.full_name, phone: user.phone, email: user.email } });
}));
router.get('/me', middleware_1.requireAuth, (0, http_1.asyncHandler)(async (req, res) => {
    const result = await pool_1.pool.query(`SELECT id, role, status, full_name, phone, email FROM users WHERE id = $1`, [req.user.id]);
    const user = result.rows[0];
    if (!user)
        throw (0, http_1.httpError)(404, 'User not found', 'USER_NOT_FOUND');
    res.json({ user: { id: user.id, role: user.role, status: user.status, fullName: user.full_name, phone: user.phone, email: user.email } });
}));
router.post('/logout', middleware_1.requireAuth, (0, http_1.asyncHandler)(async (_req, res) => {
    // Stateless JWT - client clears local storage.
    // Could extend here with token blocklist/refresh token invalidation if needed.
    res.json({ success: true, message: 'Logged out successfully' });
}));
exports.default = router;
