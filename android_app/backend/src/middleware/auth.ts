import { Request, Response, NextFunction } from 'express';
import jwt from 'jsonwebtoken';
import { randomUUID } from 'node:crypto';
import { prisma } from '../lib/prisma.js';

export interface AuthRequest extends Request {
  user?: {
    id: string;
    email: string;
    name: string;
    role: string;
  };
}

const getJwtSecret = () => process.env.JWT_SECRET || 'default-secret-change-me';
const getAccessTokenExpiry = () => process.env.JWT_ACCESS_TOKEN_EXPIRY || '15m';
const getRefreshTokenExpiry = () => process.env.JWT_REFRESH_TOKEN_EXPIRY || '7d';

export const authMiddleware = async (
  req: AuthRequest,
  res: Response,
  next: NextFunction
) => {
  try {
    const authHeader = req.headers.authorization;
    
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return res.status(401).json({ 
        message: 'Authorization header required',
        code: 'UNAUTHORIZED'
      });
    }

    const token = authHeader.substring(7);
    
    let decoded: any;
    try {
      decoded = jwt.verify(token, getJwtSecret());
    } catch (err) {
      return res.status(401).json({ 
        message: 'Invalid or expired token',
        code: 'TOKEN_INVALID'
      });
    }

    // Verify user exists and is active
    const user = await prisma.user.findUnique({
      where: { id: decoded.userId },
      select: { id: true, email: true, name: true, role: true, isActive: true }
    });

    if (!user || !user.isActive) {
      return res.status(401).json({ 
        message: 'User not found or inactive',
        code: 'USER_INACTIVE'
      });
    }

    req.user = {
      id: user.id,
      email: user.email,
      name: user.name,
      role: user.role
    };

    next();
  } catch (error) {
    console.error('Auth middleware error:', error);
    res.status(500).json({ 
      message: 'Authentication error',
      code: 'AUTH_ERROR'
    });
  }
};

export const requireRole = (roles: string[]) => {
  return (req: AuthRequest, res: Response, next: NextFunction) => {
    if (!req.user) {
      return res.status(401).json({ 
        message: 'Authentication required',
        code: 'UNAUTHORIZED'
      });
    }

    if (!roles.includes(req.user.role)) {
      return res.status(403).json({ 
        message: 'Insufficient permissions',
        code: 'FORBIDDEN'
      });
    }

    next();
  };
};

export const generateTokens = (userId: string, email: string, role: string) => {
  const accessToken = jwt.sign(
    { userId, email, role },
    getJwtSecret(),
    { expiresIn: getAccessTokenExpiry() } as jwt.SignOptions
  );

  // The refresh token carries a unique `jti` so two tokens issued for the same
  // user within the same second are never byte-identical. The token is stored
  // with a unique constraint, and the expiry is only second-granular, so
  // without this a register-then-login in the same second collides with P2002.
  const refreshToken = jwt.sign(
    { userId, type: 'refresh', jti: randomUUID() },
    getJwtSecret(),
    { expiresIn: getRefreshTokenExpiry() } as jwt.SignOptions
  );

  return { accessToken, refreshToken };
};

export const verifyRefreshToken = (token: string) => {
  return jwt.verify(token, getJwtSecret()) as { userId: string; type: string };
};