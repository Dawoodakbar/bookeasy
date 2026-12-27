import { expect, test } from 'vitest';
import { freeStarts, toRealTime, type ClockSetting, type Interval } from '../src/slots.js';

const MIN = 60_000;
const HOUR = 60 * MIN;
const at = (text: string) => {
  const [hours, minutes] = text.split(':').map(Number);
  return hours! * HOUR + minutes! * MIN;
};
const show = (ms: number) => new Date(ms).toISOString().slice(11, 16);
const span = (text: string): Interval => {
  const [start, end] = text.split('-');
  return { start: at(start!), end: at(end!) };
};
const starts = (working: string[], busy: string[], minutes: number, after = -1) =>
  freeStarts(working.map(span), busy.map(span), minutes * MIN, after).map(show);

test('the example in spec.md: 9:00, 10:30, 10:45, 11:00', () => {
  expect(starts(['09:00-12:00'], ['10:00-10:30'], 60)).toEqual(['09:00', '10:30', '10:45', '11:00']);
});

test.each<[string, string[], string[], number, string[]]>([
  ['touching periods count as one', ['12:00-13:00', '11:00-12:00'], [], 90, ['11:00', '11:15', '11:30']],
  ['a service does not run through a break', ['09:00-10:00', '10:30-11:30'], [], 60, ['09:00', '10:30']],
  ['the grid restarts at each period', ['09:00-09:30', '10:10-10:40'], [], 15, ['09:00', '09:15', '10:10', '10:25']],
  ['the grid does not move after an appointment', ['09:00-10:00'], ['09:00-09:20'], 15, ['09:30', '09:45']],
  ['fits exactly between two appointments', ['09:00-11:00'], ['09:00-09:30', '10:00-11:00'], 30, ['09:30']],
  ['one minute too little', ['09:00-11:00'], ['09:00-09:30', '09:59-11:00'], 30, []],
  ['busy before, and past the end', ['09:00-10:30'], ['08:00-09:15', '10:00-12:00'], 30, ['09:15', '09:30']],
  ['busy all day', ['09:00-10:30'], ['08:00-12:00'], 5, []],
  ['a short appointment inside a long service', ['09:00-10:30'], ['09:40-09:45'], 60, []],
  ['longer than the period', ['09:00-09:30'], [], 45, []],
  ['no working hours', [], [], 5, []],
])('%s', (_name, working, busy, minutes, expected) => {
  expect(starts(working, busy, minutes)).toEqual(expected);
});

test('only starts later than now', () => {
  expect(starts(['09:00-10:00'], [], 30, at('09:15') - 1)).toEqual(['09:15', '09:30']);
  expect(starts(['09:00-10:00'], [], 30, at('09:15'))).toEqual(['09:30']);
});

test('gives the same answer as a simple minute-by-minute check, on 3000 random days', () => {
  // A small random generator with a fixed seed (mulberry32), so a failure can be repeated.
  let seed = 20270112;
  const random = (max: number) => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return Math.floor((((t ^ (t >>> 14)) >>> 0) / 2 ** 32) * max);
  };
  const DAY = 600; // Minutes; short days give more edge cases.
  let found = 0;

  for (let round = 0; round < 3000; round++) {
    const step = [1, 5, 15][random(3)]!;
    const some = (count: number, longest: number) =>
      Array.from({ length: random(count + 1) }, () => {
        const start = random(DAY / step) * step;
        return { start, end: Math.min(DAY, start + (1 + random(longest / step)) * step) };
      });
    const working = some(4, 240);
    const busy = some(6, 90);
    const duration = 5 * (1 + random(24));
    const now = random(4) === 0 ? random(DAY) : -1;

    const covers = (list: Interval[], minute: number) => list.some((i) => minute >= i.start && minute < i.end);
    const expected: number[] = [];
    let periodStart = 0;
    for (let start = 0; start < DAY; start++) {
      if (!covers(working, start)) continue;
      if (start === 0 || !covers(working, start - 1)) periodStart = start;
      const minutes = Array.from({ length: duration }, (_, i) => start + i);
      const free = minutes.every((minute) => covers(working, minute) && !covers(busy, minute));
      if ((start - periodStart) % 15 === 0 && start > now && free) expected.push(start);
    }

    const inMs = (list: Interval[]) => list.map((i) => ({ start: i.start * MIN, end: i.end * MIN }));
    const actual = freeStarts(inMs(working), inMs(busy), duration * MIN, now * MIN).map((ms) => ms / MIN);
    expect(actual, JSON.stringify({ round, working, busy, duration, now })).toEqual(expected);
    found += expected.length;
  }
  expect(found).toBeGreaterThan(3000); // The random days are not all empty.
});

// Clocks one hour ahead of UTC until 02:00 UTC, then a different setting.
const change = (offset: number): ClockSetting[] => [
  { from: -24 * HOUR, offsetMs: HOUR },
  { from: at('02:00'), offsetMs: offset },
];
const real = (text: string, clock: ClockSetting[]) => {
  const { start, end } = span(text);
  return toRealTime(start, end, clock).map((i) => `${show(i.start)}-${show(i.end)}`);
};

test.each([
  // Clocks jump from 03:00 to 04:00.
  ['01:00-02:00', ['00:00-01:00']],
  ['02:00-05:00', ['01:00-02:00', '02:00-03:00']],
  ['03:00-04:00', []],
  ['03:30-04:15', ['02:00-02:15']],
  ['04:00-05:00', ['02:00-03:00']],
])('clocks go forward: %s', (hours, expected) => {
  expect(real(hours, change(2 * HOUR))).toEqual(expected);
});

test.each([
  // Clocks go from 03:00 back to 02:00, so 02:00 to 03:00 happens twice.
  ['01:00-02:00', ['00:00-01:00']],
  ['02:30-02:45', ['01:30-01:45', '02:30-02:45']],
  ['02:00-03:00', ['01:00-02:00', '02:00-03:00']],
  ['03:00-04:00', ['03:00-04:00']],
])('clocks go back: %s', (hours, expected) => {
  expect(real(hours, change(0))).toEqual(expected);
});
