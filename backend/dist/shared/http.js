"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.asyncHandler = asyncHandler;
exports.httpError = httpError;
function asyncHandler(fn) {
    return (req, res, next) => {
        Promise.resolve(fn(req, res, next)).catch(next);
    };
}
function httpError(status, message, code = 'BAD_REQUEST') {
    const error = new Error(message);
    error.status = status;
    error.code = code;
    return error;
}
