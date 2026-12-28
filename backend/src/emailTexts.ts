export type EmailKind = 'reminder_24h' | 'reminder_2h' | 'moved' | 'cancelled';

export interface EmailFacts {
  kind: EmailKind;
  customer: string;
  practice: string;
  address: string;
  timezone: string;
  /** Such as `Tue 12 January 2027, 9:00 AM`, on the practice's clock. */
  when: string;
  staff: string;
  oldWhen: string | null;
  oldStaff: string | null;
}

/**
 * Emails are less private than the app, and a treatment can be health information. So they never
 * name the service.
 */
export function writeEmail(facts: EmailFacts): { subject: string; text: string } {
  const { customer, practice, staff } = facts;
  const address = facts.address.split(/[\r\n]+/).join(', '); // Only an address can have lines.
  const city = facts.timezone.split('/').at(-1)!.replaceAll('_', ' ');
  const at = (when: string) => `${when} (${city} time)`;
  const details = [`When: ${at(facts.when)}`, `With: ${staff}`, `Where: ${practice}, ${address}`];

  const { subject, lines } = {
    reminder_24h: () => reminder(),
    reminder_2h: () => reminder(),
    moved: () => ({
      subject: `Your appointment at ${practice} was moved to ${facts.when}`,
      lines: [
        `${practice} has moved your appointment. This is the new one:`,
        '',
        ...details,
        '',
        `Before, it was ${at(facts.oldWhen!)} with ${facts.oldStaff}.`,
        '',
        'If this does not suit you, open My appointments in BookEasy, or contact the practice.',
      ],
    }),
    cancelled: () => ({
      subject: `Your appointment at ${practice} on ${facts.when} was cancelled`,
      lines: [
        `${practice} has cancelled this appointment:`,
        '',
        ...details,
        '',
        'You can book another time in BookEasy, or contact the practice.',
      ],
    }),
  }[facts.kind]();

  function reminder() {
    return {
      subject: `Reminder: ${practice}, ${facts.when}`,
      lines: [
        'This is a reminder of your appointment:',
        '',
        ...details,
        '',
        'It is too late to change it in the app. If you cannot come, please contact the practice.',
      ],
    };
  }

  const footer = ['', 'BookEasy', 'This email was sent automatically. Nobody reads the answers to it.', ''];
  return { subject, text: [`Hello ${customer},`, '', ...lines, ...footer].join('\n') };
}
