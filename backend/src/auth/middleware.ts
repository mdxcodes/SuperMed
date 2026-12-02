import type { Request, Response, NextFunction } from 'express';
import { verifyToken } from './crypto';
import { httpError } from '../shared/http';

export type AuthUser = { id: string; role: string };

declare global {
  namespace Express { interface Request { user?: AuthUser } }
}

export function requireAuth(req: Request, _res: Response, next: NextFunction) {
  const header = req.header('authorization');
  if (!header?.startsWith('Bearer ')) return next(httpError(401, 'Authentication required', 'UNAUTHENTICATED'));
  const claims = verifyToken(header.slice(7));
  if (!claims) return next(httpError(401, 'Invalid or expired token', 'INVALID_TOKEN'));
  req.user = { id: claims.sub, role: claims.role };
  next();
}

export function requireRoles(...roles: string[]) {
  return (req: Request, _res: Response, next: NextFunction) => {
    if (!req.user) return next(httpError(401, 'Authentication required', 'UNAUTHENTICATED'));
    if (!roles.includes(req.user.role)) return next(httpError(403, 'Insufficient permissions', 'FORBIDDEN'));
    next();
  };
}
