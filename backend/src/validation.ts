import { z } from 'zod';
import { invalidInput, notFound } from './errors.js';

/** Checks a request body. The first problem found becomes the 400 message. */
export function parseBody<T>(schema: z.ZodType<T>, body: unknown): T {
  const result = schema.safeParse(body ?? {});
  if (!result.success) throw invalidInput(result.error.issues[0]?.message ?? 'Invalid input');
  return result.data;
}

/** A trimmed name of 1 to 100 characters. */
export const nameText = z
  .string('Name is required')
  .trim()
  .min(1, 'Name is required')
  .max(100, 'Name must be at most 100 characters')
  .regex(/^\P{Cc}*$/u, 'Name contains characters that are not allowed');

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

/** An ID inside a request body: a malformed one is invalid input. */
export const idText = z.string('IDs must be text').regex(UUID, 'An ID is not valid').toLowerCase();

/** An ID from the path: a malformed one cannot exist, so it is 404. */
export function pathId(value: unknown): string {
  if (typeof value !== 'string' || !UUID.test(value)) throw notFound();
  return value;
}
