import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { createTransport } from 'nodemailer';

export interface Mail {
  /** Always the same for the same email, so mail programs can see that a second copy is one. */
  id: string;
  kind: string;
  to: { name: string; address: string };
  subject: string;
  text: string;
}

/**
 * - sent: the mail server took it. That does not prove that it arrives.
 * - refused: this address or email will never be accepted.
 * - later: it was certainly not sent, and trying again can help.
 * - unsure: the connection broke when it may already have been taken.
 */
export type Outcome = { result: 'sent' } | { result: 'refused' | 'later' | 'unsure'; cause: string };
export type SendMail = (mail: Mail) => Promise<Outcome>;

export interface MailSettings {
  /** Null saves emails as files instead of sending them. */
  smtpUrl: string | null;
  from: string;
  folder: string;
}

export const createMailer = (settings: MailSettings): SendMail =>
  settings.smtpUrl === null ? saveToFolder(settings) : sendBySmtp(settings.smtpUrl, settings.from);

function message(mail: Mail, from: string) {
  const domain = /@([^\s@>]+)>?\s*$/.exec(from)?.[1] ?? 'localhost';
  return {
    from,
    to: mail.to,
    subject: mail.subject,
    messageId: `<${mail.id}@${domain}>`,
    // Asks automatic answers, such as "I am on holiday", to stay away.
    headers: { 'Auto-Submitted': 'auto-generated' },
    disableFileAccess: true,
    disableUrlAccess: true,
  };
}

/** For development: nobody gets anything, and you can open the files in a mail program. */
function saveToFolder({ from, folder }: MailSettings): SendMail {
  const transport = createTransport({ streamTransport: true, buffer: true });
  return async (mail) => {
    const { message: content } = await transport.sendMail({ ...message(mail, from), text: mail.text });
    await mkdir(folder, { recursive: true });
    const time = new Date().toISOString().slice(0, 19).replaceAll(':', '-');
    await writeFile(join(folder, `${time} ${mail.kind} ${mail.id}.eml`), content as Buffer, { mode: 0o600 });
    return { result: 'sent' };
  };
}

const isThisComputer = (host: string) => ['localhost', '127.0.0.1', '[::1]'].includes(host);

function sendBySmtp(url: string, from: string): SendMail {
  const transport = createTransport({
    url,
    // Never send the password or an email over the internet unprotected.
    requireTLS: !isThisComputer(new URL(url).hostname),
    connectionTimeout: 10_000,
    greetingTimeout: 10_000,
    socketTimeout: 20_000,
  });
  return async (mail) => {
    // The library does not say whether a connection broke before or after the email was handed
    // over. It reads the text only just before that, so an unread text was certainly not sent.
    let isHandedOver = false;
    const text = Readable.from(
      (function* () {
        isHandedOver = true;
        yield Buffer.from(mail.text);
      })(),
    );
    try {
      await transport.sendMail({ ...message(mail, from), text });
      return { result: 'sent' };
    } catch (err) {
      return describeFailure(err, isHandedOver);
    } finally {
      text.destroy();
    }
  };
}

/** The message of such an error can contain addresses, so only its codes are kept. */
function describeFailure(err: unknown, isHandedOver: boolean): Outcome {
  const { code, command, responseCode } = err as { code?: string; command?: string; responseCode?: number };
  const cause = [code, command, responseCode].filter(Boolean).join(' ') || 'unknown';
  if (responseCode) {
    // Refusing our login or our own address is a mistake in the settings, not in this email.
    const isAboutThisEmail = command === 'RCPT TO' || command === 'DATA';
    return { result: isAboutThisEmail && responseCode >= 500 ? 'refused' : 'later', cause };
  }
  if (code === 'EENVELOPE' && command === 'API') return { result: 'refused', cause };
  return { result: isHandedOver ? 'unsure' : 'later', cause };
}
