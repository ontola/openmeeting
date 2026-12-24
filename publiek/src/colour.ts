/** WCAG relative luminance and contrast, for a council's own colour. */
type Rgb = [number, number, number];

export const PAPER = '#f4f5f6';
const FALLBACK = '#1f4e79';

function rgb(hex: string): Rgb | undefined {
  const m = /^#?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(hex.trim());
  return m ? [parseInt(m[1]!, 16), parseInt(m[2]!, 16), parseInt(m[3]!, 16)] : undefined;
}

const hex = (c: Rgb): string => '#' + c.map((x) => Math.round(x).toString(16).padStart(2, '0')).join('');

function luminance(c: Rgb): number {
  const [r, g, b] = c.map((x) => {
    const s = x / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  }) as Rgb;
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function contrast(a: string, b: string): number {
  const [x, y] = [luminance(rgb(a)!), luminance(rgb(b)!)];
  return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
}

/**
 * [colour] for links, buttons and the bar: the same hue, darkened until text
 * in it reads on our lightest grey (4.5:1). White text on it then reads too.
 */
export function readable(colour: string | undefined): string {
  let c = rgb(colour ?? '') ?? rgb(FALLBACK)!;
  while (contrast(hex(c), PAPER) < 4.5) c = c.map((x) => x * 0.95) as Rgb;
  return hex(c);
}
