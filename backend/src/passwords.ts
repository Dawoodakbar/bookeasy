import { randomBytes } from 'node:crypto';
import argon2 from 'argon2';

/** Argon2id with the library's defaults; the salt and settings are stored inside the hash. */
export const hashPassword = (password: string): Promise<string> => argon2.hash(password);

const decoyHash = hashPassword(randomBytes(16).toString('hex'));

/**
 * Pass undefined when the account does not exist: a decoy is checked instead, so the
 * response time does not reveal which emails are registered.
 */
export async function checkPassword(hash: string | undefined, password: string): Promise<boolean> {
  const matches = await argon2.verify(hash ?? (await decoyHash), password);
  return hash !== undefined && matches;
}
