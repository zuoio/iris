export class AppError extends Error {
  readonly status: number;
  readonly code: string;
  readonly detail?: string;

  constructor(status: number, code: string, message: string, detail?: string) {
    super(message);
    this.name = "AppError";
    this.status = status;
    this.code = code;
    this.detail = detail;
  }
}

export function isAppError(error: unknown): error is AppError {
  return error instanceof AppError;
}

/** Upstreams can echo Authorization values in otherwise useful diagnostics. */
export function redactApiKey(value: string, apiKey: string): string {
  const token = apiKey.replace(/^bearer\s+/i, "");
  return token ? value.split(token).join("[redacted]") : value;
}
