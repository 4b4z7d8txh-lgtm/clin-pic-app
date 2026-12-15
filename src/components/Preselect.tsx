import { useMemo, useState } from 'react';
import { MONTHS } from '../lib/calendar.ts';
import { downloadZip, formatDate } from '../lib/exportZip.ts';
import { pickDiverse, scoreForPeople, type ScoreOptions } from '../lib/scoring.ts';
import { useStore } from '../lib/store.ts';
import type { Orientation, Photo } from '../lib/types.ts';
import PhotoView from './PhotoView.tsx';

interface Criteria {
  people: string[];
  mode: NonNullable<ScoreOptions['mode']>;
  from: string;
  to: string;
  months: number[];
  orientation: Orientation;
  preferSmiles: boolean;
  requireEyesOpen: boolean;
  avoidSimilar: boolean;
  minSharpness: number;
  spread: 'none' | 'month' | 'person';
  count: number;
}

const DEFAULTS: Criteria = {
  people: [],
  mode: 'any',
  from: '',
  to: '',
  months: [],
  orientation: 'any',
  preferSmiles: true,
  requireEyesOpen: true,
  avoidSimilar: true,
  minSharpness: 0.3,
  spread: 'none',
  count: 24,
};

export default function Preselect({ onCalendar }: { onCalendar: () => void }) {
  const s = useStore();
  const [c, setC] = useState<Criteria>(DEFAULTS);
  const [removed, setRemoved] = useState<Set<string>>(new Set());
  const [open, setOpen] = useState<Photo | null>(null);
  const [zipping, setZipping] = useState<number | null>(null);
  const [saveError, setSaveError] = useState<string | null>(null);
  const set = (patch: Partial<Criteria>) => {
    setC((old) => ({ ...old, ...patch }));
    setRemoved(new Set());
  };
  const people = s.selectablePeople();
  const named = people.filter((p) => p.person.name);

  const results = useMemo(() => {
    const from = c.from ? new Date(c.from).getTime() : -Infinity;
    const to = c.to ? new Date(c.to).getTime() + 864e5 : Infinity;
    const ranked: { photo: Photo; score: number; reasons: string[] }[] = [];
    for (const photo of s.photos.values()) {
      if (removed.has(photo.key)) continue;
      if (photo.date != null && (photo.date < from || photo.date >= to)) continue;
      if (photo.date == null && (c.from || c.to)) continue;
      if (c.months.length && (photo.date == null || !c.months.includes(new Date(photo.date).getMonth()))) continue;
      if (c.orientation !== 'any') {
        const land = photo.width > photo.height;
        if ((c.orientation === 'landscape') !== land) continue;
      }
      const sc = scoreForPeople(photo, c.people, {
        mode: c.mode,
        preferSmiles: c.preferSmiles,
        requireEyesOpen: c.requireEyesOpen,
      });
      if (!sc) continue;
      const faceSharp = Math.max(0, ...photo.faces.filter((f) => !c.people.length || c.people.includes(f.personId ?? '')).map((f) => f.sharpness));
      if (Math.max(photo.sharpness, faceSharp) < c.minSharpness) continue;
      ranked.push({ photo, ...sc });
    }
    const groupOf =
      c.spread === 'month'
        ? (x: (typeof ranked)[number]) => (x.photo.date == null ? null : monthKey(x.photo.date))
        : c.spread === 'person'
          ? (x: (typeof ranked)[number]) => {
              const ids = c.people.length ? c.people : people.map((p) => p.person.id);
              // credit the photo to its most prominent target person
              const f = [...x.photo.faces].sort((a, b) => b.box.w - a.box.w).find((f) => f.personId && ids.includes(f.personId));
              return f?.personId ?? null;
            }
          : undefined;
    const picked = pickDiverse(ranked, c.count, { avoidSimilar: c.avoidSimilar, groupOf });
    return { picked: picked.sort((a, b) => (a.photo.date ?? 0) - (b.photo.date ?? 0)), total: ranked.length };
  }, [s.version, c, removed]);

  const template = (patch: Partial<Criteria>) => set({ ...DEFAULTS, ...patch });
  const lastYear = new Date().getFullYear() - (new Date().getMonth() < 2 ? 1 : 0);

  const exportZip = async () => {
    setZipping(0);
    try {
      const who = c.people.map((id) => s.displayName(id)).join(' & ') || 'Selection';
      await downloadZip(
        results.picked.map((r, i) => ({
          photo: r.photo,
          name: `${String(i + 1).padStart(3, '0')} ${r.photo.date ? new Date(r.photo.date).toISOString().slice(0, 10) : ''} ${namesIn(r.photo)}`,
        })),
        `Clin Pic – ${who}`,
        (p) => setZipping(p),
      );
    } catch (e) {
      setSaveError((e as Error).message);
    } finally {
      setZipping(null);
    }
  };
  const namesIn = (p: Photo) =>
    [...new Set(p.faces.map((f) => f.personId).filter((id) => id && s.people.get(id)?.name))].map((id) => s.displayName(id)).join(', ');

  return (
    <section className="preselect">
      <div className="templates">
        <span className="muted">Templates:</span>
        <button className="template hero" onClick={onCalendar}>
          📅 Photo calendar of my children
        </button>
        <button onClick={() => template({ people: named.map((p) => p.person.id), spread: 'person', count: 5 * Math.max(1, named.length), mode: 'any' })}>
          ⭐ Best 5 of each person
        </button>
        <button onClick={() => template({ from: `${lastYear}-01-01`, to: `${lastYear}-12-31`, spread: 'month', count: 12 })}>
          🗓 {lastYear} — one per month
        </button>
        <button onClick={() => template({ people: named.map((p) => p.person.id), mode: 'all', count: 12, orientation: 'landscape' })}>
          👨‍👩‍👧 Everyone together
        </button>
      </div>

      <div className="split">
        <form className="criteria" onSubmit={(e) => e.preventDefault()}>
          <fieldset>
            <legend>Who</legend>
            {people.length === 0 && <p className="muted small">No people recognised yet.</p>}
            <div className="chips">
              {people.map(({ person, count }) => (
                <button
                  type="button"
                  key={person.id}
                  className={'chip' + (c.people.includes(person.id) ? ' on' : '')}
                  onClick={() =>
                    set({ people: c.people.includes(person.id) ? c.people.filter((x) => x !== person.id) : [...c.people, person.id] })
                  }
                >
                  {s.displayName(person.id)} <small>{count}</small>
                </button>
              ))}
            </div>
            {c.people.length > 0 && (
              <select value={c.mode} onChange={(e) => set({ mode: e.target.value as Criteria['mode'] })}>
                <option value="any">Any of them</option>
                <option value="all">All of them together</option>
                <option value="only">Only them, nobody else</option>
              </select>
            )}
          </fieldset>

          <fieldset>
            <legend>When</legend>
            <div className="row">
              <label>
                From <input type="date" value={c.from} onChange={(e) => set({ from: e.target.value })} />
              </label>
              <label>
                To <input type="date" value={c.to} onChange={(e) => set({ to: e.target.value })} />
              </label>
            </div>
            <div className="chips month-chips">
              {MONTHS.map((m, i) => (
                <button
                  type="button"
                  key={m}
                  className={'chip' + (c.months.includes(i) ? ' on' : '')}
                  onClick={() => set({ months: c.months.includes(i) ? c.months.filter((x) => x !== i) : [...c.months, i] })}
                >
                  {m.slice(0, 3)}
                </button>
              ))}
            </div>
          </fieldset>

          <fieldset>
            <legend>Quality</legend>
            <label className="slider">
              Minimum sharpness
              <input type="range" min={0} max={0.8} step={0.05} value={c.minSharpness} onChange={(e) => set({ minSharpness: +e.target.value })} />
            </label>
            <label className="check">
              <input type="checkbox" checked={c.requireEyesOpen} onChange={(e) => set({ requireEyesOpen: e.target.checked })} /> Eyes must be open
            </label>
            <label className="check">
              <input type="checkbox" checked={c.preferSmiles} onChange={(e) => set({ preferSmiles: e.target.checked })} /> Prefer smiles
            </label>
            <label className="check">
              <input type="checkbox" checked={c.avoidSimilar} onChange={(e) => set({ avoidSimilar: e.target.checked })} /> Skip near-identical shots
            </label>
            <label>
              Format
              <select value={c.orientation} onChange={(e) => set({ orientation: e.target.value as Orientation })}>
                <option value="any">Any</option>
                <option value="landscape">Landscape only</option>
                <option value="portrait">Portrait only</option>
              </select>
            </label>
          </fieldset>

          <fieldset>
            <legend>How many</legend>
            <div className="row">
              <input type="number" min={1} max={500} value={c.count} onChange={(e) => set({ count: Math.max(1, +e.target.value || 1) })} />
              <select value={c.spread} onChange={(e) => set({ spread: e.target.value as Criteria['spread'] })}>
                <option value="none">best overall</option>
                <option value="month">spread over months</option>
                <option value="person">spread over people</option>
              </select>
            </div>
          </fieldset>
          <button type="button" className="linklike" onClick={() => template({})}>
            Reset criteria
          </button>
        </form>

        <div className="results">
          <div className="toolbar">
            <b>{results.picked.length} picked</b>
            <span className="muted">from {results.total} matching photos</span>
            <span className="spacer" />
            <button className="primary" disabled={!results.picked.length || zipping != null} onClick={exportZip}>
              {zipping != null ? `Zipping… ${Math.round(zipping)}%` : 'Download originals (ZIP)'}
            </button>
          </div>
          {saveError && <p className="warning">{saveError}</p>}
          {removed.size > 0 && (
            <p className="muted small">
              {removed.size} removed by you — replaced by the next best.{' '}
              <button className="linklike" onClick={() => setRemoved(new Set())}>
                Undo
              </button>
            </p>
          )}
          <div className="grid">
            {results.picked.map((r) => (
              <div key={r.photo.key} className="thumb pick">
                <button className="imgbtn" onClick={() => setOpen(r.photo)}>
                  <img src={r.photo.thumbUrl} alt="" loading="lazy" />
                </button>
                <span className="score">{Math.round(r.score * 100)}</span>
                <button className="remove" title="Remove from selection" onClick={() => setRemoved(new Set([...removed, r.photo.key]))}>
                  ✕
                </button>
                <span className="thumb-meta">
                  {formatDate(r.photo.date)}
                  {r.reasons.length > 0 && <> · {r.reasons.slice(0, 2).join(', ')}</>}
                </span>
              </div>
            ))}
          </div>
          {!results.picked.length && <p className="muted">No photo matches these criteria — try relaxing them.</p>}
        </div>
      </div>
      {open && <PhotoView photo={open} onClose={() => setOpen(null)} />}
    </section>
  );
}

function monthKey(ms: number) {
  const d = new Date(ms);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
}
