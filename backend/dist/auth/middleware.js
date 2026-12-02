"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.requireAuth = requireAuth;
exports.requireRoles = requireRoles;
const crypto_1 = require("./crypto");
const http_1 = require("../shared/http");
function requireAuth(req, _res, next) {
    const header = req.header('authorization');
    if (!header?.startsWith('Bearer '))
        return next((0, http_1.httpError)(401, 'Authentication required', 'UNAUTHENTICATED'));
    const claims = (0, crypto_1.verifyToken)(header.slice(7));
    if (!claims)
        return next((0, http_1.httpError)(401, 'Invalid or expired token', 'INVALID_TOKEN'));
    req.user = { id: claims.sub, role: claims.role };
    next();
}
function requireRoles(...roles) {
    return (req, _res, next) => {
        if (!req.user)
            return next((0, http_1.httpError)(401, 'Authentication required', 'UNAUTHENTICATED'));
        if (!roles.includes(req.user.role))
            return next((0, http_1.httpError)(403, 'Insufficient permissions', 'FORBIDDEN'));
        next();
    };
}
