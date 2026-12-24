/** Dutch dates, always in Dutch time, wherever the server runs. */
const timeZone = 'Europe/Amsterdam';
const format = (o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat('nl-NL', { timeZone, ...o });

const long = format({ weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
const short = format({ day: 'numeric', month: 'long', year: 'numeric' });
const clock = format({ hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });
const monthName = new Intl.DateTimeFormat('nl-NL', { timeZone: 'UTC', month: 'long', year: 'numeric' });
const iso = new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' });

export const longDate = (d: Date): string => long.format(d);
export const shortDate = (d: Date): string => short.format(d);
export const time = (d: Date): string => clock.format(d);
/** The Dutch calendar day, as 2027-01-20. */
export const day = (d: Date): string => iso.format(d);
/** The Dutch month, as 2027-01. */
export const month = (d: Date): string => day(d).slice(0, 7);
/** "januari 2027" for 2027-01. */
export const monthLabel = (m: string): string => monthName.format(new Date(`${m}-01T12:00:00Z`));
