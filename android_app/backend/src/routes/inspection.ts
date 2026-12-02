import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { validate } from '../middleware/validate.js';
import { AppError } from '../middleware/errorHandler.js';
import { asyncHandler } from '../middleware/errorHandler.js';
import { AuthRequest } from '../middleware/auth.js';
import {
  createInspectionSchema,
  updateInspectionSchema,
  inspectionIdSchema,
  ambulanceIdParamSchema,
} from '../utils/validation.js';
import { isAmbulanceEligible, getLatestInspectionOutcome } from '../services/ambulanceEligibility.js';

export const inspectionRouter = Router();

// All inspection routes require AMBULANCE_PROVIDER or ADMIN role
import { requireRole } from '../middleware/auth.js';
inspectionRouter.use(requireRole(['AMBULANCE_PROVIDER', 'ADMIN']));

// POST /inspections/ambulance/:ambulanceId - Create a new inspection record
inspectionRouter.post('/ambulance/:ambulanceId', validate(createInspectionSchema), asyncHandler(async (req: AuthRequest, res) => {
  const { outcome, checklistItems, mandatoryEquipmentChecks, documentChecks, failedItems, notes, validUntil } = req.body;

  // Verify ambulance exists
  const ambulance = await prisma.ambulance.findUnique({
    where: { id: req.params.ambulanceId },
    include: { provider: true },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  // Ownership check: provider can only inspect their own ambulances
  if (req.user!.role === 'AMBULANCE_PROVIDER') {
    const provider = await prisma.ambulanceProvider.findUnique({
      where: { userId: req.user!.id },
    });
    if (!provider || ambulance.providerId !== provider.id) {
      throw new AppError('Not authorized to inspect this ambulance', 403, 'FORBIDDEN');
    }
  }

  const inspection = await prisma.ambulanceInspection.create({
    data: {
      ambulanceId: req.params.ambulanceId,
      inspectorId: req.user!.id,
      outcome,
      checklistItems: JSON.stringify(checklistItems),
      mandatoryEquipmentChecks: mandatoryEquipmentChecks ? JSON.stringify(mandatoryEquipmentChecks) : null,
      documentChecks: documentChecks ? JSON.stringify(documentChecks) : null,
      failedItems: failedItems ? JSON.stringify(failedItems) : null,
      notes,
      validUntil: validUntil ? new Date(validUntil) : null,
    },
    include: {
      ambulance: { select: { id: true, callSign: true, type: true } },
      inspector: { select: { id: true, name: true, email: true } },
    },
  });

  res.status(201).json({ inspection });
}));

// GET /inspections/ambulance/:ambulanceId/eligibility - Check ambulance dispatch eligibility
inspectionRouter.get('/ambulance/:ambulanceId/eligibility', validate(ambulanceIdParamSchema), asyncHandler(async (req: AuthRequest, res) => {
  const ambulance = await prisma.ambulance.findUnique({
    where: { id: req.params.ambulanceId },
    include: { provider: true },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  // Ownership check
  if (req.user!.role === 'AMBULANCE_PROVIDER') {
    const provider = await prisma.ambulanceProvider.findUnique({
      where: { userId: req.user!.id },
    });
    if (!provider || ambulance.providerId !== provider.id) {
      throw new AppError('Not authorized to view this ambulance', 403, 'FORBIDDEN');
    }
  }

  // Use a representative priority to get capability check too
  const eligibility = await isAmbulanceEligible(req.params.ambulanceId, 'P2');
  const latest = await getLatestInspectionOutcome(req.params.ambulanceId);

  res.json({
    ambulanceId: req.params.ambulanceId,
    eligible: eligibility.eligible,
    reasons: eligibility.reasons,
    blockedEquipment: eligibility.blockedEquipment,
    failedInspectionAt: eligibility.failedInspectionAt,
    latestInspection: latest,
  });
}));

// PATCH /inspections/:id - Update an inspection record (before it is superseded)
inspectionRouter.patch('/:id', validate(updateInspectionSchema), asyncHandler(async (req: AuthRequest, res) => {
  const inspection = await prisma.ambulanceInspection.findUnique({
    where: { id: req.params.id },
    include: { ambulance: { include: { provider: true } } },
  });

  if (!inspection) {
    throw new AppError('Inspection not found', 404, 'NOT_FOUND');
  }

  // Ownership check
  if (req.user!.role === 'AMBULANCE_PROVIDER') {
    const provider = await prisma.ambulanceProvider.findUnique({
      where: { userId: req.user!.id },
    });
    if (!provider || inspection.ambulance.providerId !== provider.id) {
      throw new AppError('Not authorized to update this inspection', 403, 'FORBIDDEN');
    }
  }

  const updateData: any = { ...req.body };
  if (req.body.checklistItems) updateData.checklistItems = JSON.stringify(req.body.checklistItems);
  if (req.body.mandatoryEquipmentChecks) updateData.mandatoryEquipmentChecks = JSON.stringify(req.body.mandatoryEquipmentChecks);
  if (req.body.documentChecks) updateData.documentChecks = JSON.stringify(req.body.documentChecks);
  if (req.body.failedItems) updateData.failedItems = JSON.stringify(req.body.failedItems);
  if (req.body.validUntil) updateData.validUntil = new Date(req.body.validUntil);

  const updated = await prisma.ambulanceInspection.update({
    where: { id: req.params.id },
    data: updateData,
    include: {
      ambulance: { select: { id: true, callSign: true, type: true } },
      inspector: { select: { id: true, name: true, email: true } },
    },
  });

  res.json({ inspection: updated });
}));

// GET /inspections/ambulance/:ambulanceId - List inspection history for an ambulance
inspectionRouter.get('/ambulance/:ambulanceId', asyncHandler(async (req: AuthRequest, res) => {
  const ambulance = await prisma.ambulance.findUnique({
    where: { id: req.params.ambulanceId },
    include: { provider: true },
  });

  if (!ambulance) {
    throw new AppError('Ambulance not found', 404, 'NOT_FOUND');
  }

  // Ownership check
  if (req.user!.role === 'AMBULANCE_PROVIDER') {
    const provider = await prisma.ambulanceProvider.findUnique({
      where: { userId: req.user!.id },
    });
    if (!provider || ambulance.providerId !== provider.id) {
      throw new AppError('Not authorized to view inspections for this ambulance', 403, 'FORBIDDEN');
    }
  }

  const inspections = await prisma.ambulanceInspection.findMany({
    where: { ambulanceId: req.params.ambulanceId },
    include: {
      inspector: { select: { id: true, name: true, email: true } },
    },
    orderBy: { inspectedAt: 'desc' },
  });

  res.json({ inspections });
}));

// GET /inspections/:id - Get a single inspection with full details
inspectionRouter.get('/:id', validate(inspectionIdSchema), asyncHandler(async (req: AuthRequest, res) => {
  const inspection = await prisma.ambulanceInspection.findUnique({
    where: { id: req.params.id },
    include: {
      ambulance: { select: { id: true, callSign: true, type: true, providerId: true } },
      inspector: { select: { id: true, name: true, email: true } },
    },
  });

  if (!inspection) {
    throw new AppError('Inspection not found', 404, 'NOT_FOUND');
  }

  // Ownership check
  if (req.user!.role === 'AMBULANCE_PROVIDER') {
    const provider = await prisma.ambulanceProvider.findUnique({
      where: { userId: req.user!.id },
    });
    if (!provider || inspection.ambulance.providerId !== provider.id) {
      throw new AppError('Not authorized to view this inspection', 403, 'FORBIDDEN');
    }
  }

  res.json({ inspection });
}));

// GET /inspections/provider/all - List all inspections for the provider's fleet
inspectionRouter.get('/provider/all', asyncHandler(async (req: AuthRequest, res) => {
  const provider = await prisma.ambulanceProvider.findUnique({
    where: { userId: req.user!.id },
  });

  if (!provider) {
    throw new AppError('Provider profile not found', 404, 'PROVIDER_NOT_FOUND');
  }

  const inspections = await prisma.ambulanceInspection.findMany({
    where: {
      ambulance: { providerId: provider.id },
    },
    include: {
      ambulance: { select: { id: true, callSign: true, type: true } },
      inspector: { select: { id: true, name: true, email: true } },
    },
    orderBy: { inspectedAt: 'desc' },
  });

  res.json({ inspections });
}));