"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.hashPassword = hashPassword;
exports.verifyPassword = verifyPassword;
exports.issueToken = issueToken;
exports.verifyToken = verifyToken;
const node_crypto_1 = require("node:crypto");
const env_1 = require("../config/env");
function hashPassword(password) {
    const salt = (0, node_crypto_1.randomBytes)(16).toString('hex');
    const hash = (0, node_crypto_1.scryptSync)(password, salt, 64).toString('hex');
    return `${salt}:${hash}`;
}
function verifyPassword(password, stored) {
    if (!stored)
        return false;
    const [salt, expected] = stored.split(':');
    if (!salt || !expected)
        return false;
    const actual = (0, node_crypto_1.scryptSync)(password, salt, 64).toString('hex');
    return (0, node_crypto_1.timingSafeEqual)(Buffer.from(actual, 'hex'), Buffer.from(expected, 'hex'));
}
function issueToken(claims) {
    const payload = Buffer.from(JSON.stringify(claims)).toString('base64url');
    const sig = (0, node_crypto_1.createHmac)('sha256', env_1.env.JWT_SECRET).update(payload).digest('base64url');
    return `${payload}.${sig}`;
}
function verifyToken(token) {
    const [payload, sig] = token.split('.');
    if (!payload || !sig)
        return null;
    const expected = (0, node_crypto_1.createHmac)('sha256', env_1.env.JWT_SECRET).update(payload).digest('base64url');
    if (sig.length !== expected.length || !(0, node_crypto_1.timingSafeEqual)(Buffer.from(sig), Buffer.from(expected)))
        return null;
    try {
        const claims = JSON.parse(Buffer.from(payload, 'base64url').toString());
        if (!claims.sub || !claims.role || !claims.exp || claims.exp <= Math.floor(Date.now() / 1000))
            return null;
        return claims;
    }
    catch {
        return null;
    }
}
