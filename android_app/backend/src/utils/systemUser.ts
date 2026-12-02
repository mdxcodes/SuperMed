import { prisma } from '../lib/prisma.js';

let systemUserIdCache: string | null = null;

export async function getSystemUserId(): Promise<string> {
  if (systemUserIdCache) return systemUserIdCache;
  
  let systemUser = await prisma.user.findFirst({ where: { email: 'system@internal' } });
  if (!systemUser) {
    systemUser = await prisma.user.create({
      data: {
        email: 'system@internal',
        passwordHash: 'system',
        name: 'System',
        role: 'ADMIN',
        isActive: true
      }
    });
  }
  systemUserIdCache = systemUser.id;
  return systemUserIdCache;
}

export function setSystemUserIdForTest(id: string) {
  systemUserIdCache = id;
}

export function clearSystemUserIdCache() {
  systemUserIdCache = null;
}