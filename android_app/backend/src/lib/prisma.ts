import { PrismaClient } from '@prisma/client';

const globalForPrisma = globalThis as unknown as { prisma: PrismaClient };

const isTest = process.env.NODE_ENV === 'test' || process.env.VITEST === 'true';

export const prisma = globalForPrisma.prisma || new PrismaClient({
  log: isTest ? ['error'] : (process.env.NODE_ENV === 'development' ? ['query', 'error', 'warn'] : ['error']),
  datasources: {
    db: {
      url: isTest ? 'file:./test.db' : (process.env.DATABASE_URL || 'file:./dev.db')
    }
  }
});

if (process.env.NODE_ENV !== 'production') globalForPrisma.prisma = prisma;