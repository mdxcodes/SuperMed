import { Request, Response, NextFunction } from 'express';
import { AnyZodObject, ZodError } from 'zod';
import { AppError } from './errorHandler.js';

export const validate = (schema: AnyZodObject) => 
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      await schema.parseAsync({
        body: req.body,
        query: req.query,
        params: req.params,
      });
      return next();
    } catch (error) {
      if (error instanceof ZodError) {
        return next(new AppError(
          'Validation failed',
          400,
          'VALIDATION_ERROR',
          error.errors.map(e => ({
            field: e.path.join('.'),
            message: e.message
          }))
        ));
      }
      return next(error);
    }
  };