import { Router } from 'express';
import { z } from 'zod';
import { pool } from '../db/pool';
import { asyncHandler, httpError } from '../shared/http';
import { issueToken, verifyPassword } from './crypto';
import { requireAuth } from './middleware';

const router = Router();

const loginSchema = z.object({
  phone: z.string().min(7).max(32),
  password: z.string().min(1).max(128),
});

router.post('/login', asyncHandler(async (req, res) => {
  const input = loginSchema.parse(req.body);
  const result = await pool.query(
    `SELECT id, role, status, full_name, phone, email, password_hash FROM users WHERE phone = $1 LIMIT 1`,
    [input.phone]
  );
  const user = result.rows[0];
  if (!user || user.status !== 'ACTIVE' || !verifyPassword(input.password, user.password_hash)) {
    throw httpError(401, 'Invalid credentials', 'INVALID_CREDENTIALS');
  }
  const token = issueToken({ sub: user.id, role: user.role, exp: Math.floor(Date.now() / 1000) + 60 * 60 * 12 });
  res.json({ token, user: { id: user.id, role: user.role, fullName: user.full_name, phone: user.phone, email: user.email } });
}));

router.get('/me', requireAuth, asyncHandler(async (req, res) => {
  const result = await pool.query(`SELECT id, role, status, full_name, phone, email FROM users WHERE id = $1`, [req.user!.id]);
  const user = result.rows[0];
  if (!user) throw httpError(404, 'User not found', 'USER_NOT_FOUND');
  res.json({ user: { id: user.id, role: user.role, status: user.status, fullName: user.full_name, phone: user.phone, email: user.email } });
}));

export default router;
