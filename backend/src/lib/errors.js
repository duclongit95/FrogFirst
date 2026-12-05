// Uniform error handling: every error response is { error, code, ...extra }.

export class AppError extends Error {
  constructor(status, code, message, extra = {}) {
    super(message);
    this.status = status;
    this.code = code;
    this.extra = extra;
  }
}

export const badRequest = (message, extra) => new AppError(400, 'bad_request', message, extra);
export const notFound = (what = 'Resource') => new AppError(404, 'not_found', `${what} not found`);

/** Wrap async route handlers so rejections reach the error middleware. */
export const ah = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

export function errorMiddleware(err, req, res, _next) {
  if (err instanceof AppError) {
    return res.status(err.status).json({ error: err.message, code: err.code, ...err.extra });
  }
  if (err?.name === 'ValidationError') {
    const fields = Object.fromEntries(Object.entries(err.errors || {}).map(([k, v]) => [k, v.message]));
    return res.status(400).json({ error: err.message, code: 'validation_error', fields });
  }
  if (err?.name === 'CastError') {
    return res.status(400).json({ error: `Invalid ${err.path}: ${err.value}`, code: 'invalid_id' });
  }
  if (err?.type === 'entity.parse.failed') {
    return res.status(400).json({ error: 'Invalid JSON body', code: 'invalid_json' });
  }
  if (err?.type === 'entity.too.large') {
    return res.status(413).json({ error: 'Request body too large', code: 'too_large' });
  }
  console.error('[error]', req.method, req.originalUrl, err);
  return res.status(500).json({ error: err?.message || 'Internal error', code: 'internal' });
}

export function notFoundMiddleware(req, res) {
  res.status(404).json({ error: `No route ${req.method} ${req.originalUrl}`, code: 'not_found' });
}
