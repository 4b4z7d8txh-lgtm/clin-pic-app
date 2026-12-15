import { isNearDuplicate, monthFit, recency, scoreForPeople } from './scoring.ts';
import type { Orientation, Person, Photo } from './types.ts';

export const MONTHS = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/** Slot 0 is the cover, slots 1..12 are January..December. */
export const COVER = 0;
/** Special override value: everybody together. */
export const EVERYONE = '__everyone__';

export interface CalendarOptions {
  childIds: string[];
  people: Person[];
  orientation: Orientation;
  matchSeason: boolean;
  preferRecent: boolean;
  assignment: 'smart' | 'rotate';
  includeCover: boolean;
  /** slot → person id (or EVERYONE) chosen by hand */
  overrides: Record<number, string>;
  /** slot → photo key chosen by hand */
  pins: Record<number, string>;
}

export interface Candidate {
  photo: Photo;
  score: number;
  reasons: string[];
}

export interface SlotPlan {
  slot: number;
  month: number | null;
  /** The person this page is about, or EVERYONE */
  who: string | null;
  assignedBy: 'birthday' | 'smart' | 'rotate' | 'manual' | 'cover' | 'none';
  pick: Candidate | null;
  pinned: boolean;
  alternatives: Candidate[];
}

export interface CalendarPlan {
  slots: SlotPlan[];
  warnings: string[];
}

const DAY = 864e5;

export function planCalendar(photos: Photo[], o: CalendarOptions): CalendarPlan {
  const warnings: string[] = [];
  const nameOf = (id: string) => o.people.find((p) => p.id === id)?.name || 'Unnamed person';
  const newest = Math.max(0, ...photos.map((p) => p.date ?? 0));

  // ---- base scores per child (month independent) --------------------------
  const base = new Map<string, Candidate[]>();
  for (const id of o.childIds) {
    const list: Candidate[] = [];
    for (const photo of photos) {
      const s = scoreForPeople(photo, [id], { orientation: o.orientation, preferSmiles: true });
      if (s) list.push({ photo, score: s.score, reasons: s.reasons });
    }
    base.set(id, list);
    if (!list.length) warnings.push(`No photos found of ${nameOf(id)}.`);
  }
  const everyone = groupCandidates(photos, o);

  const forMonth = (list: Candidate[], month: number | null): Candidate[] =>
    list
      .map((c) => {
        let score = c.score * 0.55;
        let w = 0.55;
        const reasons = [...c.reasons];
        if (o.matchSeason && month != null) {
          const fit = monthFit(c.photo.date, month);
          score += 0.35 * fit;
          w += 0.35;
          if (fit === 1) reasons.unshift(`taken in ${MONTHS[month]}`);
          else if (fit >= 0.6) reasons.unshift('same season');
        }
        if (o.preferRecent) {
          score += 0.1 * recency(c.photo.date, newest);
          w += 0.1;
        }
        return { photo: c.photo, score: score / w, reasons };
      })
      .sort((a, b) => b.score - a.score);

  const candidatesFor = (who: string | null, month: number | null) =>
    who == null ? [] : forMonth(who === EVERYONE ? everyone : base.get(who) ?? [], month);

  // ---- who goes on which month --------------------------------------------
  const who: (string | null)[] = new Array(12).fill(null);
  const by: SlotPlan['assignedBy'][] = new Array(12).fill('none');
  for (let m = 0; m < 12; m++) {
    const ov = o.overrides[m + 1];
    if (ov) {
      who[m] = ov;
      by[m] = 'manual';
    }
  }
  for (const id of o.childIds) {
    const bd = o.people.find((p) => p.id === id)?.birthday;
    if (!bd) continue;
    const m = Number(bd.slice(5, 7)) - 1;
    if (m >= 0 && m < 12 && who[m] == null) {
      who[m] = id;
      by[m] = 'birthday';
    }
  }

  const active = o.childIds.filter((id) => (base.get(id)?.length ?? 0) > 0);
  if (active.length) {
    const free = MONTHS.map((_, m) => m).filter((m) => who[m] == null);
    if (o.assignment === 'rotate' || !o.matchSeason) {
      let i = 0;
      for (const m of free) {
        // don't give the same child two months in a row if it can be avoided
        if (active.length > 1 && who[(m + 11) % 12] === active[i % active.length]) i++;
        who[m] = active[i % active.length];
        by[m] = 'rotate';
        i++;
      }
    } else if (free.length) {
      // Smart: give every month to the child whose photos fit that month best,
      // keeping the number of months per child balanced. Solved optimally
      // (Hungarian algorithm) so one early choice can't force a bad one later.
      const quota = Math.ceil(12 / active.length);
      const cap = new Map(active.map((id) => [id, Math.max(0, quota - who.filter((w) => w === id).length)]));
      while ([...cap.values()].reduce((a, b) => a + b, 0) < free.length) for (const id of active) cap.set(id, cap.get(id)! + 1);
      const cols: string[] = [];
      for (const id of active) for (let i = 0; i < cap.get(id)!; i++) cols.push(id);

      const fitValue = new Map<string, number[]>();
      for (const id of active) {
        const list = base.get(id)!;
        fitValue.set(
          id,
          MONTHS.map((_, m) => {
            const vals = list
              .map((c) => 0.45 * c.score + 0.55 * monthFit(c.photo.date, m) + (o.preferRecent ? 0.1 * recency(c.photo.date, newest) : 0))
              .sort((a, b) => b - a);
            return (vals[0] + (vals[1] ?? vals[0] * 0.8)) / 2;
          }),
        );
      }
      const cost = free.map((m) => cols.map((id) => -fitValue.get(id)![m]));
      const assignment = hungarian(cost);
      free.forEach((m, r) => {
        who[m] = cols[assignment[r]];
        by[m] = 'smart';
      });
    }
  }

  // ---- which photo goes on which page ---------------------------------------
  const slots: SlotPlan[] = [];
  if (o.includeCover) {
    const ov = o.overrides[COVER];
    slots.push(emptySlot(COVER, null, ov ?? EVERYONE, ov ? 'manual' : 'cover'));
  }
  for (let m = 0; m < 12; m++) slots.push(emptySlot(m + 1, m, who[m], by[m]));

  const lists = new Map<number, Candidate[]>();
  for (const s of slots) lists.set(s.slot, candidatesFor(s.who, s.month));

  const used: Photo[] = [];
  // pinned photos first
  for (const s of slots) {
    const key = o.pins[s.slot];
    if (!key) continue;
    const list = lists.get(s.slot)!;
    let c = list.find((x) => x.photo.key === key) ?? null;
    if (!c) {
      const photo = photos.find((p) => p.key === key);
      if (photo) c = { photo, score: 0, reasons: ['chosen by you'] };
    }
    if (c) {
      s.pick = c;
      s.pinned = true;
      used.push(c.photo);
    }
  }

  // scarce slots (few good candidates) choose first
  const open = slots.filter((s) => !s.pick);
  open.sort((a, b) => strongCount(lists.get(a.slot)!) - strongCount(lists.get(b.slot)!));
  for (const s of open) {
    const list = lists.get(s.slot)!;
    let best: Candidate | null = null;
    let bestScore = -Infinity;
    for (const c of list.slice(0, 200)) {
      if (used.includes(c.photo)) continue;
      // prefer different scenes and days across the calendar (but never leave a page empty)
      const dup = used.some((u) => isNearDuplicate(u, c.photo));
      const sameDay = used.some((u) => u.date != null && c.photo.date != null && Math.abs(u.date - c.photo.date) < DAY / 2);
      const v = c.score - (dup ? 0.3 : 0) - (sameDay ? 0.08 : 0);
      if (v > bestScore) {
        best = c;
        bestScore = v;
      }
    }
    if (best) {
      s.pick = best;
      used.push(best.photo);
    } else if (s.who) {
      const label = s.month == null ? 'the cover' : MONTHS[s.month];
      warnings.push(`No unused photo left for ${label}.`);
    }
  }

  for (const s of slots) {
    s.alternatives = lists
      .get(s.slot)!
      .filter((c) => c.photo !== s.pick?.photo && !used.includes(c.photo))
      .slice(0, 12);
  }

  return { slots, warnings };
}

/** Photos with several (ideally all) of the children together. */
function groupCandidates(photos: Photo[], o: CalendarOptions): Candidate[] {
  const out: Candidate[] = [];
  const k = o.childIds.length;
  if (!k) return out;
  for (const photo of photos) {
    const present = new Set(photo.faces.map((f) => f.personId).filter((id) => id && o.childIds.includes(id)));
    if (present.size < Math.min(2, k)) continue;
    const s = scoreForPeople(photo, o.childIds, { orientation: o.orientation, preferSmiles: true });
    if (!s) continue;
    const share = present.size / k;
    const reasons = share === 1 ? ['everyone', ...s.reasons] : [`${present.size} of ${k}`, ...s.reasons];
    out.push({ photo, score: s.score * (0.5 + 0.5 * share), reasons });
  }
  return out;
}

function emptySlot(slot: number, month: number | null, who: string | null, assignedBy: SlotPlan['assignedBy']): SlotPlan {
  return { slot, month, who, assignedBy, pick: null, pinned: false, alternatives: [] };
}

/**
 * Minimum-cost assignment of rows to distinct columns (rows ≤ columns).
 * Returns the chosen column for every row.
 */
export function hungarian(cost: number[][]): number[] {
  const n = cost.length;
  const m = cost[0]?.length ?? 0;
  const u = new Array(n + 1).fill(0);
  const v = new Array(m + 1).fill(0);
  const p = new Array(m + 1).fill(0);
  const way = new Array(m + 1).fill(0);
  for (let i = 1; i <= n; i++) {
    p[0] = i;
    let j0 = 0;
    const minv = new Array(m + 1).fill(Infinity);
    const used = new Array(m + 1).fill(false);
    do {
      used[j0] = true;
      const i0 = p[j0];
      let delta = Infinity;
      let j1 = 0;
      for (let j = 1; j <= m; j++) {
        if (used[j]) continue;
        const cur = cost[i0 - 1][j - 1] - u[i0] - v[j];
        if (cur < minv[j]) {
          minv[j] = cur;
          way[j] = j0;
        }
        if (minv[j] < delta) {
          delta = minv[j];
          j1 = j;
        }
      }
      for (let j = 0; j <= m; j++) {
        if (used[j]) {
          u[p[j]] += delta;
          v[j] -= delta;
        } else minv[j] -= delta;
      }
      j0 = j1;
    } while (p[j0] !== 0);
    do {
      const j1 = way[j0];
      p[j0] = p[j1];
      j0 = j1;
    } while (j0);
  }
  const res = new Array(n).fill(-1);
  for (let j = 1; j <= m; j++) if (p[j]) res[p[j] - 1] = j - 1;
  return res;
}

function strongCount(list: Candidate[]): number {
  return list.filter((c) => c.score > 0.55).length;
}

/** Days of a month as rows of 7 (null = padding), weeks starting Monday or Sunday. */
export function monthGrid(year: number, month: number, weekStartsMonday: boolean): (number | null)[][] {
  const first = new Date(year, month, 1).getDay(); // 0 = Sunday
  const offset = weekStartsMonday ? (first + 6) % 7 : first;
  const days = new Date(year, month + 1, 0).getDate();
  const cells: (number | null)[] = [...new Array(offset).fill(null)];
  for (let d = 1; d <= days; d++) cells.push(d);
  while (cells.length % 7) cells.push(null);
  const rows: (number | null)[][] = [];
  for (let i = 0; i < cells.length; i += 7) rows.push(cells.slice(i, i + 7));
  return rows;
}
