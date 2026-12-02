import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { validate } from '../middleware/validate.js';
import { AppError } from '../middleware/errorHandler.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { AuthRequest } from '../middleware/auth.js';
import {
  createAmbulanceSchema,
  updateAmbulanceSchema,
  ambulanceIdSchema,
  createEquipmentSchema,
  updateEquipmentSchema,
  equipmentIdSchema,
  assignOperatorToAmbulanceSchema,
  removeOperatorFromAmbulanceSchema,
} from '../utils/validation.js';

export const providerRouter = Router();

// All provider routes require AMBULANCE_PROVIDER role
import { requireRole } from '../middleware/auth.js';
providerRouter.use(requireRole(['AMBULANCE_PROVIDER', 'ADMIN']));

// GET /provider/profile - Get provider profile for authenticated user
providerRouter.get('/profile', asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
    include: {
      ambulances: {
        include: {
          equipment: true,
          operators: { include: { user: { select: { id: true, name: true, email: true } } } },
          inspections: { take: 1, orderBy: { inspectedAt: 'desc' } },
        },
      },
    },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'NOT_FOUND');
  }

  res.json({ provider });
}));

// POST /provider/ambulances - Register a new ambulance
providerRouter.post('/ambulances', validate(createAmbulanceSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { callSign, type, providerName, currentLat, currentLng, capabilities, status } = req.body;

  // Verify callSign is unique
  const existing = await prisma.ambulance.findUnique({ where: { callSign } });
  if (existing) {
    throw new AppError('Call sign already in use', 409, 'CALLSIGN_EXISTS');
  }

  // Get provider for this user
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.create({
    data: {
      callSign,
      type,
      providerName: providerName || provider.name,
      providerId: provider.id,
      currentLat,
      currentLng,
      capabilities: capabilities || '',
      status: status || 'AVAILABLE',
      isActive: true,
    },
    include: { equipment: true, operators: true },
  });

  res.status(201).json({ ambulance });
}));

// GET /provider/ambulances - List provider's ambulances with search/filter
providerRouter.get('/ambulances', asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const { status, type, isActive, search } = req.query;
  const where: any = { providerId: provider.id };

  if (status) where.status = status;
  if (type) where.type = type;
  if (isActive !== undefined) where.isActive = isActive === 'true';

  let ambulances = await prisma.ambulance.findMany({
    where,
    include: {
      equipment: true,
      operators: {
        include: { user: { select: { id: true, name: true, email: true, isActive: true } } },
      },
      inspections: { take: 1, orderBy: { inspectedAt: 'desc' } },
    },
    orderBy: { createdAt: 'desc' },
  });

  // The search term is matched in application code so the behaviour is
  // identical on SQLite and PostgreSQL. Prisma's `mode: 'insensitive'` is not
  // supported on SQLite, and relying on each engine's native LIKE casing would
  // make the fleet list behave differently per environment. A provider's own
  // fleet is small, so this stays cheap.
  if (typeof search === 'string' && search.trim().length > 0) {
    const needle = search.trim().toLowerCase();
    ambulances = ambulances.filter(
      (a) =>
        a.callSign.toLowerCase().includes(needle) ||
        (a.providerName?.toLowerCase().includes(needle) ?? false) ||
        (a.capabilities?.toLowerCase().includes(needle) ?? false)
    );
  }

  res.json({ ambulances });
}));

// GET /provider/ambulances/:id - Get single ambulance with full details
providerRouter.get('/ambulances/:id', validate(ambulanceIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.findFirst({
    where: { id: req.params.id, providerId: provider.id },
    include: {
      equipment: true,
      operators: { include: { user: { select: { id: true, name: true, email: true, isActive: true } } } },
      inspections: { orderBy: { inspectedAt: 'desc' } },
      assignments: { include: { emergency: { select: { id: true, type: true, status: true } } } },
    },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  res.json({ ambulance });
}));

// PATCH /provider/ambulances/:id - Update ambulance
providerRouter.patch('/ambulances/:id', validate(updateAmbulanceSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.findFirst({
    where: { id: req.params.id, providerId: provider.id },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  // Check callSign uniqueness if changing
  if (req.body.callSign && req.body.callSign !== ambulance.callSign) {
    const existing = await prisma.ambulance.findUnique({ where: { callSign: req.body.callSign } });
    if (existing) {
      throw new AppError('Call sign already in use', 409, 'CALLSIGN_EXISTS');
    }
  }

  const updated = await prisma.ambulance.update({
    where: { id: req.params.id },
    data: req.body,
    include: { equipment: true, operators: true },
  });

  res.json({ ambulance: updated });
}));

// DELETE /provider/ambulances/:id - Soft delete (set isActive=false)
providerRouter.delete('/ambulances/:id', validate(ambulanceIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.findFirst({
    where: { id: req.params.id, providerId: provider.id },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  // Check for active assignments
  const activeAssignments = await prisma.assignment.findFirst({
    where: {
      ambulanceId: req.params.id,
      assignmentStatus: { in: ['PENDING', 'ACCEPTED'] },
      currentTripState: { notIn: ['COMPLETED', 'CANCELLED'] },
    },
  });

  if (activeAssignments) {
    throw new AppError('Cannot deactivate ambulance with active assignments', 409, 'ACTIVE_ASSIGNMENTS');
  }

  await prisma.ambulance.update({
    where: { id: req.params.id },
    data: { isActive: false, status: 'OUT_OF_SERVICE' },
  });

  res.json({ message: 'Ambulance deactivated' });
}));

// Equipment routes

// POST /provider/ambulances/:ambulanceId/equipment - Add equipment to ambulance
providerRouter.post('/ambulances/:ambulanceId/equipment', validate(createEquipmentSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.findFirst({
    where: { id: req.params.ambulanceId, providerId: provider.id },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  const equipment = await prisma.equipment.create({
    data: {
      ...req.body,
      ambulanceId: req.params.ambulanceId,
    },
  });

  res.status(201).json({ equipment });
}));

// GET /provider/ambulances/:ambulanceId/equipment - List equipment for ambulance
providerRouter.get('/ambulances/:ambulanceId/equipment', asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.findFirst({
    where: { id: req.params.ambulanceId, providerId: provider.id },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  const equipment = await prisma.equipment.findMany({
    where: { ambulanceId: req.params.ambulanceId },
    orderBy: { category: 'asc' },
  });

  res.json({ equipment });
}));

// PATCH /provider/equipment/:id - Update equipment
providerRouter.patch('/equipment/:id', validate(updateEquipmentSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const equipment = await prisma.equipment.findFirst({
    where: { id: req.params.id, ambulance: { providerId: provider.id } },
  });

  if (!equipment) {
    throw new AppError('Equipment not found', 404, 'NOT_FOUND');
  }

  const updated = await prisma.equipment.update({
    where: { id: req.params.id },
    data: req.body,
  });

  res.json({ equipment: updated });
}));

// DELETE /provider/equipment/:id - Delete equipment
providerRouter.delete('/equipment/:id', validate(equipmentIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const equipment = await prisma.equipment.findFirst({
    where: { id: req.params.id, ambulance: { providerId: provider.id } },
  });

  if (!equipment) {
    throw new AppError('Equipment not found', 404, 'NOT_FOUND');
  }

  await prisma.equipment.delete({ where: { id: req.params.id } });
  res.json({ message: 'Equipment removed' });
}));

// Operator assignment

// POST /provider/ambulances/:ambulanceId/operators - Assign operator to ambulance
providerRouter.post('/ambulances/:ambulanceId/operators', validate(assignOperatorToAmbulanceSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.findFirst({
    where: { id: req.params.ambulanceId, providerId: provider.id },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  const operatorProfile = await prisma.operatorProfile.findUnique({
    where: { userId: req.body.operatorId },
    include: { user: true },
  });

  if (!operatorProfile) {
    throw new AppError('Operator profile not found', 404, 'OPERATOR_NOT_FOUND');
  }

  if (!operatorProfile.user.isActive) {
    throw new AppError('Operator account is inactive', 400, 'OPERATOR_INACTIVE');
  }

  // Check if operator is already assigned to another ambulance
  if (operatorProfile.ambulanceId && operatorProfile.ambulanceId !== req.params.ambulanceId) {
    throw new AppError('Operator is already assigned to another ambulance', 409, 'OPERATOR_ASSIGNED');
  }

  await prisma.operatorProfile.update({
    where: { userId: req.body.operatorId },
    data: { ambulanceId: req.params.ambulanceId },
  });

  res.json({ message: 'Operator assigned to ambulance' });
}));

// DELETE /provider/ambulances/:ambulanceId/operators - Remove operator from ambulance
providerRouter.delete('/ambulances/:ambulanceId/operators', validate(removeOperatorFromAmbulanceSchema), asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const ambulance = await prisma.ambulance.findFirst({
    where: { id: req.params.ambulanceId, providerId: provider.id },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  // Find operator assigned to this ambulance
  const operatorProfile = await prisma.operatorProfile.findFirst({
    where: { ambulanceId: req.params.ambulanceId },
  });

  if (!operatorProfile) {
    throw new AppError('No operator assigned to this ambulance', 404, 'NO_OPERATOR');
  }

  await prisma.operatorProfile.update({
    where: { id: operatorProfile.id },
    data: { ambulanceId: null },
  });

  res.json({ message: 'Operator removed from ambulance' });
}));