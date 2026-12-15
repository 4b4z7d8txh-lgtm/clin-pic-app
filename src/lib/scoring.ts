import type { FaceRec, Orientation, Photo, PhotoAnalysis } from './types.ts';

export const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);

type Scorable = Pick<PhotoAnalysis, 'faces' | 'width' | 'height' | 'sharpness' | 'exposure' | 'date' | 'dhash'>;

/** A face counts as "in the picture" (not a tiny background face). */
export function isSignificant(face: FaceRec, all: FaceRec[]): boolean {
  const biggest = Math.max(...all.map((f) => f.box.w));
  return face.box.w >= 0.045 || face.box.w >= biggest * 0.5;
}

/** How prominent a face is: ~5% of image width → 0, ~30% → 1. */
export function prominence(face: FaceRec): number {
  return clamp01((Math.sqrt(face.box.w * face.box.h) - 0.04) / 0.26);
}

export function orientationOf(p: { width: number; height: number }): Exclude<Orientation, 'any'> | 'square' {
  const r = p.width / p.height;
  if (r > 1.1) return 'landscape';
  if (r < 0.9) return 'portrait';
  return 'square';
}

export function orientationFit(p: { width: number; height: number }, want: Orientation): number {
  if (want === 'any') return 1;
  const o = orientationOf(p);
  if (o === want) return 1;
  if (o === 'square') return 0.8;
  return 0.45;
}

export function hamming(a: string, b: string): number {
  let d = 0;
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) d++;
  return d;
}

/** Two shots of (almost) the same scene. */
export function isNearDuplicate(a: Scorable, b: Scorable): boolean {
  if (a.dhash && b.dhash && hamming(a.dhash, b.dhash) <= 10) return true;
  if (a.date != null && b.date != null && Math.abs(a.date - b.date) < 4000) return true;
  return false;
}

export interface ScoreOptions {
  preferSmiles?: boolean;
  orientation?: Orientation;
  requireEyesOpen?: boolean;
  /** 'any' = at least one target person, 'all' = every target together, 'only' = nobody else in the shot */
  mode?: 'any' | 'all' | 'only';
}

export interface Scored {
  score: number;
  reasons: string[];
}

/**
 * Score a photo for a set of target people. Returns null if the photo does
 * not satisfy the hard criteria (person missing, eyes closed when required…).
 */
export function scoreForPeople(photo: Scorable, personIds: string[], opts: ScoreOptions = {}): Scored | null {
  const mode = opts.mode ?? 'any';
  const sig = photo.faces.filter((f) => isSignificant(f, photo.faces));
  const targets = sig.filter((f) => f.personId && personIds.includes(f.personId));
  const present = new Set(targets.map((f) => f.personId));

  if (personIds.length > 0) {
    if (present.size === 0) return null;
    if (mode === 'all' && present.size < personIds.length) return null;
  }
  const others = sig.length - targets.length;
  if (mode === 'only' && others > 0) return null;

  const reasons: string[] = [];
  const focus = personIds.length > 0 ? targets : sig;

  let prom = 0.5,
    happy = 0.5,
    eyes = 0.75,
    faceSharp = photo.sharpness;
  if (focus.length) {
    prom = avg(focus.map(prominence));
    happy = avg(focus.map((f) => f.happy));
    const known = focus.filter((f) => f.eyesOpen != null).map((f) => f.eyesOpen as number);
    if (known.length) eyes = Math.min(...known);
    faceSharp = avg(focus.map((f) => f.sharpness));
  }
  if (opts.requireEyesOpen && eyes < 0.35) return null;

  // The target people should be the stars of the photo.
  const solo = personIds.length ? targets.length / Math.max(1, targets.length + others) : 1;

  const wSmile = opts.preferSmiles === false ? 0.05 : 0.17;
  let score =
    0.22 * prom +
    0.2 * faceSharp +
    0.08 * photo.sharpness +
    0.1 * photo.exposure +
    wSmile * happy +
    0.1 * eyes +
    0.13 * solo;
  score /= 0.83 + wSmile;
  score *= orientationFit(photo, opts.orientation ?? 'any');

  if (happy > 0.7) reasons.push('smiling');
  if (personIds.length === 1 && others === 0) reasons.push('solo');
  if (prom > 0.55) reasons.push('close-up');
  if (faceSharp > 0.7) reasons.push('sharp');
  if (eyes < 0.35) reasons.push('eyes closed?');
  if (photo.exposure < 0.45) reasons.push('dark/bright');
  if (faceSharp < 0.3) reasons.push('blurry');

  return { score: clamp01(score), reasons };
}

function avg(xs: number[]) {
  return xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : 0;
}

/** Circular distance between two months (0..6). */
export function monthDistance(a: number, b: number): number {
  const d = Math.abs(a - b) % 12;
  return Math.min(d, 12 - d);
}

/** 1 = photo taken in that month, decreasing for neighbouring months (same season). */
export function monthFit(date: number | null, month: number): number {
  if (date == null) return 0;
  const d = monthDistance(new Date(date).getMonth(), month);
  return [1, 0.6, 0.25, 0.05, 0, 0, 0][d];
}

/** 1 = among the newest photos in the library, 0 = three or more years older. */
export function recency(date: number | null, newest: number): number {
  if (date == null) return 0.3;
  const years = (newest - date) / (365.25 * 864e5);
  return clamp01(1 - years / 3);
}

/** Pick the best `count` photos, optionally spread over groups and without near-duplicates. */
export function pickDiverse<T extends { photo: Photo | Scorable; score: number }>(
  ranked: T[],
  count: number,
  opts: { avoidSimilar?: boolean; groupOf?: (item: T) => string | null } = {},
): T[] {
  const sorted = [...ranked].sort((a, b) => b.score - a.score);
  const chosen: T[] = [];
  const ok = (c: T) => !opts.avoidSimilar || !chosen.some((x) => isNearDuplicate(x.photo, c.photo));

  if (!opts.groupOf) {
    for (const c of sorted) {
      if (chosen.length >= count) break;
      if (ok(c)) chosen.push(c);
    }
    return chosen;
  }

  // Round-robin across groups so every month / person gets its turn.
  const groups = new Map<string, T[]>();
  for (const c of sorted) {
    const g = opts.groupOf(c);
    if (g == null) continue;
    if (!groups.has(g)) groups.set(g, []);
    groups.get(g)!.push(c);
  }
  const queues = [...groups.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([, v]) => v);
  let progress = true;
  while (chosen.length < count && progress) {
    progress = false;
    for (const q of queues) {
      if (chosen.length >= count) break;
      while (q.length) {
        const c = q.shift()!;
        if (ok(c)) {
          chosen.push(c);
          progress = true;
          break;
        }
      }
    }
  }
  return chosen;
}
