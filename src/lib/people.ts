import type { FaceRec, Person } from './types.ts';

/** Faces closer than this (euclidean distance between embeddings) are the same person. */
export const MATCH_DISTANCE = 0.5;
/** Unnamed groups closer than this to a named person are offered as a merge suggestion. */
export const SUGGEST_DISTANCE = 0.6;
const EXEMPLARS_PER_PERSON = 60;

export function distance(a: Float32Array, b: Float32Array): number {
  let s = 0;
  for (let i = 0; i < a.length; i++) {
    const d = a[i] - b[i];
    s += d * d;
  }
  return Math.sqrt(s);
}

export function newId(prefix = 'p'): string {
  return prefix + '_' + Math.random().toString(36).slice(2, 10) + Date.now().toString(36).slice(-4);
}

/**
 * Keeps a sample of face embeddings for each person and assigns new faces to
 * the closest one. Comparing against several examples (not just an average)
 * copes much better with children, whose faces change a lot over the years.
 */
export class FaceIndex {
  private byPerson = new Map<string, Float32Array[]>();
  private seen = new Map<string, number>();

  clear() {
    this.byPerson.clear();
    this.seen.clear();
  }

  add(personId: string, d: Float32Array) {
    let list = this.byPerson.get(personId);
    if (!list) this.byPerson.set(personId, (list = []));
    const n = (this.seen.get(personId) ?? 0) + 1;
    this.seen.set(personId, n);
    if (list.length < EXEMPLARS_PER_PERSON) list.push(d);
    else {
      // reservoir sampling keeps a fair sample across all years
      const j = Math.floor(Math.random() * n);
      if (j < EXEMPLARS_PER_PERSON) list[j] = d;
    }
  }

  remove(personId: string) {
    this.byPerson.delete(personId);
    this.seen.delete(personId);
  }

  nearest(d: Float32Array, exclude: string[] = [], only?: (id: string) => boolean): { id: string; dist: number } | null {
    let best: { id: string; dist: number } | null = null;
    for (const [id, list] of this.byPerson) {
      if (exclude.includes(id) || (only && !only(id))) continue;
      for (const e of list) {
        const dist = distance(d, e);
        if (!best || dist < best.dist) best = { id, dist };
      }
    }
    return best;
  }

  /** Smallest distance between any example of two people. */
  between(a: string, b: string): number {
    const la = this.byPerson.get(a) ?? [];
    const lb = this.byPerson.get(b) ?? [];
    let best = Infinity;
    for (const x of la) for (const y of lb) best = Math.min(best, distance(x, y));
    return best;
  }
}

/**
 * Give every identifiable face a person: the nearest known one if close
 * enough, otherwise a brand-new (unnamed) person. Returns newly created people.
 */
export function assignFaces(faces: FaceRec[], index: FaceIndex, isActive: (id: string) => boolean): Person[] {
  const created: Person[] = [];
  const fresh = new Set<string>();
  const ok = (id: string) => fresh.has(id) || isActive(id);
  for (const f of faces) {
    if (f.personId || !f.descriptor) continue;
    const hit = index.nearest(f.descriptor, f.rejected ?? [], ok);
    if (hit && hit.dist < MATCH_DISTANCE) {
      f.personId = hit.id;
    } else {
      const p: Person = { id: newId(), name: '', birthday: null, hidden: false, createdAt: Date.now() };
      created.push(p);
      fresh.add(p.id);
      f.personId = p.id;
    }
    index.add(f.personId, f.descriptor);
  }
  return created;
}
