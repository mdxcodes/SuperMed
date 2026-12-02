import { Request, Response, NextFunction } from 'express';
import { ZodError } from 'zod';
import { Prisma } from '@prisma/client';

export class AppError extends Error {
  constructor(
    public message: string,
    public statusCode: number = 500,
    public code: string = 'INTERNAL_ERROR',
    public details?: any
  ) {
    super(message);
    this.name = 'AppError';
  }
}

// Normalize phone: strip + prefix, detect country code, convert to +91 format for lookup
const normalizePhoneForLookup = (phone: string): string => {
  if (!phone) return phone;
  // Strip leading + and any country code, keep only digits
  const digits = phone.replace(/^\+/, '').replace(/\s/g, '');
  // If it's 10 digits (local), prepend +91 (India)
  // If it's 11 digits starting with 1 (US/Canada), prepend +91 after removing 1
  // If it's 12 digits starting with 91 (India with +91), keep as +91 + rest
  if (digits.length === 10) return '+91' + digits;
  if (digits.length === 11 && digits.startsWith('1')) return '+91' + digits.slice(1);
  if (digits.startsWith('91') && digits.length === 12) return '+' + digits;
  // Default: assume already in +91 format or unknown, return as +91 + digits
  return '+91' + digits;
};

export const errorHandler = (
  err: Error,
  _req: Request,
  res: Response,
  _next: NextFunction
) => {
  console.error('Error:', err);

  // Zod validation errors
  if (err instanceof ZodError) {
    return res.status(400).json({
      message: 'Validation failed',
      code: 'VALIDATION_ERROR',
      details: err.errors.map(e => ({
        field: e.path.join('.'),
        message: e.message
      }))
    });
  }

  // Prisma errors
  if (err instanceof Prisma.PrismaClientKnownRequestError) {
    if (err.code === 'P2002') {
      return res.status(409).json({
        message: 'Resource already exists',
        code: 'CONFLICT',
        details: err.meta
      });
    }
    if (err.code === 'P2025') {
      return res.status(404).json({
        message: 'Resource not found',
        code: 'NOT_FOUND'
      });
    }
  }

  // App errors
  if (err instanceof AppError) {
    return res.status(err.statusCode).json({
      message: err.message,
      code: err.code,
      details: err.details
    });
  }

  // Default error
  return res.status(500).json({
    message: 'Internal server error',
    code: 'INTERNAL_ERROR'
  });
};

type AsyncRouteHandler = (
  req: Request,
  res: Response,
  next: NextFunction
) => Promise<unknown> | unknown;

export const asyncHandler = (fn: AsyncRouteHandler) => {
  return (req: Request, res: Response, next: NextFunction) => {
    Promise.resolve(fn(req, res, next)).catch(next);
  };
};