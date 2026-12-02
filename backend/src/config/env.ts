import * as dotenv from 'dotenv';
dotenv.config();

export const env = {
  NODE_ENV: process.env.NODE_ENV || 'development',
  PORT: parseInt(process.env.PORT || '8080', 10),
  DATABASE_URL: process.env.DATABASE_URL || 'postgres://postgres:postgres@localhost:5432/emergency_platform',
  JWT_SECRET: process.env.JWT_SECRET || 'change-this-development-secret',
  WS_PATH: process.env.WS_PATH || '/ws',
  MAP_PROVIDER: process.env.MAP_PROVIDER || 'mock',
};