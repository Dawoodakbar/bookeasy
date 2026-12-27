// Works out free start times. Only arithmetic: no database, no HTTP, no clock.
// All moments are milliseconds since 1970 in UTC. An interval includes its start, not its end.

export interface Interval {
  start: number;
  end: number;
}

/** From this moment on, the practice's clock is this far ahead of UTC (negative = behind). */
export interface ClockSetting {
  from: number;
  offsetMs: number;
}

export const SLOT_STEP_MS = 15 * 60 * 1000;

/**
 * The real moments at which the practice's clock shows a time inside these local hours.
 * `localStart` and `localEnd` are the clock's reading written as if it were UTC.
 *
 * Each clock setting is handled separately. So hours skipped when clocks go forward give
 * nothing, and hours repeated when clocks go back count twice.
 */
export function toRealTime(localStart: number, localEnd: number, clock: ClockSetting[]): Interval[] {
  return clock
    .map(({ from, offsetMs }, i) => ({
      start: Math.max(localStart - offsetMs, from),
      end: Math.min(localEnd - offsetMs, clock[i + 1]?.from ?? Infinity),
    }))
    .filter(({ start, end }) => start < end);
}

/** Sorts intervals and joins those that touch or overlap. */
export function joinIntervals(intervals: Interval[]): Interval[] {
  const joined: Interval[] = [];
  for (const { start, end } of [...intervals].sort((a, b) => a.start - b.start)) {
    const last = joined.at(-1);
    if (last && start <= last.end) last.end = Math.max(last.end, end);
    else joined.push({ start, end });
  }
  return joined;
}

/**
 * Start times, in order, at which something this long fits: inside one working period, clear
 * of everything busy, and later than `after`. Tried every 15 minutes from each period's start.
 */
export function freeStarts(working: Interval[], busy: Interval[], durationMs: number, after: number): number[] {
  const starts: number[] = [];
  const blocks = joinIntervals(busy);
  let next = 0; // The first block that has not ended yet; it only moves forward.
  for (const period of joinIntervals(working)) {
    for (let start = period.start; start + durationMs <= period.end; start += SLOT_STEP_MS) {
      while (next < blocks.length && blocks[next]!.end <= start) next++;
      const block = blocks[next];
      if (start > after && (!block || start + durationMs <= block.start)) starts.push(start);
    }
  }
  return starts;
}
