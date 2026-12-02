import { Router } from 'express';
import bcrypt from 'bcryptjs';
import { prisma } from '../lib/prisma.js';
import { generateTokens, verifyRefreshToken } from '../middleware/auth.js';
import { validate } from '../middleware/validate.js';
import { loginSchema, refreshTokenSchema, registerSchema } from '../utils/validation.js';
import { AppError } from '../middleware/errorHandler.js';
import { asyncHandler } from '../middleware/errorHandler.js';

export const authRouter = Router();

// POST /auth/login
// Accepts either email or phone (10 digits normalized to +91XXXXX)
// Looks up user by email or phone, verifies password, returns JWT
const normalizePhoneForAuth = (phone: string): string => {
  if (!phone) return phone;
  // Strip leading + and any country code, keep only digits
  const digits = phone.replace(/^\+/, '').replace(/\s/g, '');
  // If it's 10 digits (local), prepend +91 (India)
  // If it's 11 digits starting with 1 (US/Canada format), remove 1 and prepend +91
  // If it's already +91 or 12 digits starting with 91, keep normalized
  if (digits.length === 10) return '+91' + digits;
  if (digits.length === 11 && digits.startsWith('1')) return '+91' + digits.slice(1);
  if (digits.startsWith('91') && digits.length === 12) return '+' + digits;
  // Default: assume already in +91 format
  return '+' + digits;
};

authRouter.post('/login', validate(loginSchema), asyncHandler(async (req, res) => {
  const { email, phone, password } = req.body;

  // Build where clause: look up by email if provided, otherwise by phone
  const normalizedPhone = phone ? normalizePhoneForAuth(phone) : undefined;
  const where = email
    ? { email }
    : normalizedPhone
      ? { phone: normalizedPhone.replace(/^\+?91/, '') }
      : {};

  // Use findFirst for phone lookup (email is unique, phone is not)
  // findUnique only accepts fields that are marked with @unique in the schema
  const user = await prisma.user.findFirst({
    where,
    include: {
      operatorProfile: true,
    }
  });

  if (!user || !user.isActive) {
    throw new AppError('Invalid credentials', 401, 'INVALID_CREDENTIALS');
  }

  const isValidPassword = await bcrypt.compare(password, user.passwordHash);
  if (!isValidPassword) {
    throw new AppError('Invalid credentials', 401, 'INVALID_CREDENTIALS');
  }

  const { accessToken, refreshToken } = generateTokens(user.id, user.email, user.role);

  // Store refresh token
  await prisma.refreshToken.create({
    data: {
      token: refreshToken,
      userId: user.id,
      expiresAt: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000), // 7 days
    }
  });

  // Return user without password
  const { passwordHash, ...userWithoutPassword } = user;

  res.json({
    accessToken,
    refreshToken,
    user: userWithoutPassword
  });
}));

// POST /auth/register - Public registration creates PATIENT accounts only
authRouter.post('/register', validate(registerSchema), asyncHandler(async (req, res) => {
  const { email, password, name, phone } = req.body;

  // Check for existing user
  const existingUser = await prisma.user.findUnique({
    where: { email },
  });

  if (existingUser) {
    throw new AppError('Email already registered', 409, 'EMAIL_EXISTS');
  }

  // Hash password
  const passwordHash = await bcrypt.hash(password, 10);

  // Create user with PATIENT role only (public registration never allows privileged roles)
  const user = await prisma.user.create({
    data: {
      email,
      passwordHash,
      name,
      phone,
      role: 'PATIENT',
      isActive: true,
    },
  });

  // Generate tokens
  const { accessToken, refreshToken } = generateTokens(user.id, user.email, user.role);

  // Store refresh token
  await prisma.refreshToken.create({
    data: {
      token: refreshToken,
      userId: user.id,
      expiresAt: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000), // 7 days
    }
  });

  // Return user without password
  const { passwordHash: _hash, ...userWithoutPassword } = user;

  res.status(201).json({
    accessToken,
    refreshToken,
    user: userWithoutPassword
  });
}));

// POST /auth/refresh
authRouter.post('/refresh', validate(refreshTokenSchema), asyncHandler(async (req, res) => {
  const { refreshToken } = req.body;

  let decoded: { userId: string; type: string };
  try {
    decoded = verifyRefreshToken(refreshToken);
  } catch {
    throw new AppError('Invalid refresh token', 401, 'TOKEN_INVALID');
  }

  if (decoded.type !== 'refresh') {
    throw new AppError('Invalid token type', 401, 'TOKEN_INVALID');
  }

  // Verify token exists in database and not expired
  const storedToken = await prisma.refreshToken.findUnique({
    where: { token: refreshToken },
    include: { user: true }
  });

  if (!storedToken || storedToken.expiresAt < new Date()) {
    throw new AppError('Refresh token expired or revoked', 401, 'TOKEN_EXPIRED');
  }

  if (!storedToken.user.isActive) {
    throw new AppError('User inactive', 401, 'USER_INACTIVE');
  }

  // Generate new tokens
  const { accessToken, refreshToken: newRefreshToken } = generateTokens(
    storedToken.user.id,
    storedToken.user.email,
    storedToken.user.role
  );

  // Revoke old refresh token and create new one
  await prisma.$transaction([
    prisma.refreshToken.delete({ where: { id: storedToken.id } }),
    prisma.refreshToken.create({
      data: {
        token: newRefreshToken,
        userId: storedToken.user.id,
        expiresAt: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000),
      }
    })
  ]);

  res.json({
    accessToken,
    refreshToken: newRefreshToken
  });
}));

// POST /auth/logout
authRouter.post('/logout', asyncHandler(async (req, res) => {
  const authHeader = req.headers.authorization;
  if (authHeader?.startsWith('Bearer ')) {
    const token = authHeader.substring(7);
    try {
      const decoded = verifyRefreshToken(token);
      await prisma.refreshToken.deleteMany({
        where: { userId: decoded.userId }
      });
    } catch {
      // Ignore invalid tokens on logout
    }
  }
  res.json({ message: 'Logged out successfully' });
}));

// GET /auth/me
authRouter.get('/me', asyncHandler(async (req, res) => {
  const authHeader = req.headers.authorization;
  if (!authHeader?.startsWith('Bearer ')) {
    throw new AppError('Authorization required', 401, 'UNAUTHORIZED');
  }

  const token = authHeader.substring(7);
  const jwt = await import('jsonwebtoken');
  const JWT_SECRET = process.env.JWT_SECRET || 'default-secret-change-me';
  
  let decoded: any;
  try {
    decoded = jwt.default.verify(token, JWT_SECRET);
  } catch {
    throw new AppError('Invalid token', 401, 'TOKEN_INVALID');
  }

  const user = await prisma.user.findUnique({
    where: { id: decoded.userId },
    include: { operatorProfile: true }
  });

  if (!user || !user.isActive) {
    throw new AppError('User not found', 404, 'NOT_FOUND');
  }

  const { passwordHash, ...userWithoutPassword } = user;
  res.json({ user: userWithoutPassword });
}));