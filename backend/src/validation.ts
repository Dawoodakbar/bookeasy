import { z } from 'zod';
import { ApiError, type ErrorCode, type Fields } from './errors.js';

/**
 * Checks a request body or query, and reports every wrong field at once.
 *
 * `check` is for what one field alone cannot tell: comparing two fields, or asking the database.
 * It gets the fields that are fine so far, so it still runs when another field is wrong.
 */
export async function parseInput<Shape extends z.ZodRawShape>(
  schema: z.ZodObject<Shape>,
  input: unknown,
  check?: (valid: Partial<z.output<z.ZodObject<Shape>>>) => Fields | Promise<Fields>,
): Promise<z.output<z.ZodObject<Shape>>> {
  const source = input ?? {};
  if (typeof source !== 'object' || Array.isArray(source)) {
    throw new ApiError('INVALID_INPUT', { message: 'The request body must be a JSON object' });
  }

  const names = Object.keys(schema.shape);
  const values: Record<string, unknown> = {};
  const problems: Fields = {};
  for (const name of names) {
    const result = z.safeParse(schema.shape[name]!, (source as Record<string, unknown>)[name]);
    if (result.success) values[name] = result.data;
    else problems[name] = result.error.issues[0]?.message ?? 'This is not valid';
  }
  const valid = values as z.output<z.ZodObject<Shape>>;
  const found = { ...(await check?.(valid)), ...problems };

  const fields = Object.fromEntries(names.filter((name) => found[name]).map((name) => [name, found[name]!]));
  const first = Object.values(fields)[0];
  if (first) throw new ApiError('INVALID_INPUT', { message: first, fields });
  return valid;
}

/** A trimmed name of 1 to 100 characters. */
export const nameText = z
  .string('Name is required')
  .trim()
  .min(1, 'Name is required')
  .max(100, 'Name must be at most 100 characters')
  .regex(/^\P{Cc}*$/u, 'Name contains characters that are not allowed');

export const currency = z.enum(
  ['PKR', 'USD', 'EUR', 'GBP', 'INR', 'AED', 'SAR', 'CAD', 'AUD'],
  'Currency is not supported',
);

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

/** An ID inside a request body or query: a malformed one is invalid input. */
export const idText = z.string('An ID is missing or not valid').regex(UUID, 'An ID is not valid').toLowerCase();

/** An ID from the path: a malformed one cannot exist, so it gives the same 404 as an unknown one. */
export function pathId(value: unknown, notFound: ErrorCode): string {
  if (typeof value !== 'string' || !UUID.test(value)) throw new ApiError(notFound);
  return value;
}
