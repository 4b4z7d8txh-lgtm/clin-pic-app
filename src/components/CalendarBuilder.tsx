import { useEffect, useMemo, useRef, useState } from 'react';
import { EVERYONE, MONTHS, planCalendar, type CalendarOptions, type SlotPlan } from '../lib/calendar.ts';
import { loadSetting, saveSetting } from '../lib/db.ts';
import { downloadZip, formatDate, safe } from '../lib/exportZip.ts';
import { useStore } from '../lib/store.ts';
import type { Orientation, Photo } from '../lib/types.ts';
import { calendarPdf } from '../lib/calendarPdf.ts';
import { inClaude, saveFile } from '../lib/save.ts';
import CalendarPrint from './CalendarPrint.tsx';
import PhotoView from './PhotoView.tsx';

export interface CalendarSettings {
  year: number;
  title: string;
  childIds: string[];
  orientation: Orientation;
  matchSeason: boolean;
  preferRecent: boolean;
  assignment: 'smart' | 'rotate';
  includeCover: boolean;
  weekStartsMonday: boolean;
  overrides: Record<number, string>;
  pins: Record<number, string>;
}

const nextYear = new Date().getFullYear() + (new Date().getMonth() >= 6 ? 1 : 0);
const DEFAULTS: CalendarSettings = {
  year: nextYear,
  title: 'Our year',
  childIds: [],
  orientation: 'landscape',
  matchSeason: true,
  preferRecent: true,
  assignment: 'smart',
  includeCover: true,
  weekStartsMonday: true,
  overrides: {},
  pins: {},
};

const ASSIGNED_LABEL: Record<SlotPlan['assignedBy'], string> = {
  birthday: '🎂 birthday month',
  smart: 'best photos for this month',
  rotate: 'taking turns',
  manual: 'chosen by you',
  cover: 'everyone together',
  none: '',
};

export default function CalendarBuilder({ onPeople }: { onPeople: () => void }) {
  const s = useStore();
  const [cfg, setCfg] = useState<CalendarSettings | null>(null);
  const [view, setView] = useState<Photo | null>(null);
  const [printing, setPrinting] = useState(false);
  const [zipping, setZipping] = useState<number | null>(null);
  const [pdfing, setPdfing] = useState<string | null>(null);
  const [saveError, setSaveError] = useState<string | null>(null);

  useEffect(() => {
    void loadSetting<CalendarSettings>('calendar').then((saved) => setCfg({ ...DEFAULTS, ...saved }));
  }, []);
  useEffect(() => {
    if (cfg) void saveSetting('calendar', cfg);
  }, [cfg]);

  useEffect(() => {
    const done = () => setPrinting(false);
    window.addEventListener('afterprint', done);
    return () => window.removeEventListener('afterprint', done);
  }, []);

  const named = s.selectablePeople().filter((p) => p.person.name);

  // first visit: preselect all named people
  const autoPicked = useRef(false);
  useEffect(() => {
    if (!cfg || autoPicked.current || !named.length) return;
    autoPicked.current = true;
    if (!cfg.childIds.some((id) => s.people.has(id))) setCfg({ ...cfg, childIds: named.map((p) => p.person.id) });
  }, [cfg, named.length, s.people]);

  const childIds = (cfg?.childIds ?? []).filter((id) => s.people.has(id));
  const plan = useMemo(() => {
    if (!cfg || !childIds.length) return null;
    const opts: CalendarOptions = { ...cfg, childIds, people: [...s.people.values()] };
    return planCalendar(s.sortedPhotos(), opts);
  }, [s.version, cfg, childIds.join()]);

  if (!cfg) return null;
  const set = (patch: Partial<CalendarSettings>) => setCfg({ ...cfg, ...patch });

  if (!named.length) {
    return (
      <section className="empty-state">
        <h2>First, tell Clin Pic who your children are</h2>
        <p>Open the People page and type a name under each child's face. Add their birthday too — they'll get their birthday month.</p>
        <button className="primary" onClick={onPeople}>
          Go to People
        </button>
      </section>
    );
  }

  const choose = (slot: number, who: string) => {
    const overrides = { ...cfg.overrides };
    if (who) overrides[slot] = who;
    else delete overrides[slot];
    const pins = { ...cfg.pins };
    delete pins[slot];
    set({ overrides, pins });
  };
  const pin = (slot: number, key: string | null) => {
    const pins = { ...cfg.pins };
    if (key) pins[slot] = key;
    else delete pins[slot];
    set({ pins });
  };

  const exportZip = async () => {
    if (!plan) return;
    setZipping(0);
    try {
      await downloadZip(
        plan.slots
          .filter((x) => x.pick)
          .map((x) => ({
            photo: x.pick!.photo,
            name: x.month == null ? '00 Cover' : `${String(x.month + 1).padStart(2, '0')} ${MONTHS[x.month]} – ${whoName(x.who)}`,
          })),
        `${cfg.title} ${cfg.year}`,
        (p) => setZipping(p),
      );
    } catch (e) {
      setSaveError((e as Error).message);
    } finally {
      setZipping(null);
    }
  };

  const exportPdf = async () => {
    if (!plan) return;
    setSaveError(null);
    setPdfing('Preparing…');
    try {
      const blob = await calendarPdf(plan, { ...cfg, childIds }, s.people, (d, t) => setPdfing(`Page ${d} of ${t}…`));
      setPdfing('Saving…');
      await saveFile(blob, safe(`${cfg.title} ${cfg.year}`) + '.pdf');
    } catch (e) {
      setSaveError((e as Error).message);
    } finally {
      setPdfing(null);
    }
  };

  const whoName = (who: string | null) => (who === EVERYONE ? 'Everyone' : who ? s.displayName(who) : '');

  const print = () => setPrinting(true);

  return (
    <section className="calendar">
      <div className="split no-print">
        <form className="criteria" onSubmit={(e) => e.preventDefault()}>
          <fieldset>
            <legend>Calendar</legend>
            <div className="row">
              <label>
                Year
                <input type="number" value={cfg.year} onChange={(e) => set({ year: +e.target.value || nextYear })} />
              </label>
              <label className="grow">
                Title
                <input value={cfg.title} onChange={(e) => set({ title: e.target.value })} />
              </label>
            </div>
          </fieldset>
          <fieldset>
            <legend>Children</legend>
            {named.map(({ person, count }) => {
              const on = cfg.childIds.includes(person.id);
              return (
                <div key={person.id} className="child-row">
                  <label className="check">
                    <input
                      type="checkbox"
                      checked={on}
                      onChange={() => set({ childIds: on ? cfg.childIds.filter((x) => x !== person.id) : [...cfg.childIds, person.id] })}
                    />
                    {person.name} <small className="muted">{count}</small>
                  </label>
                  {on && (
                    <input
                      type="date"
                      title="Birthday"
                      value={person.birthday ?? ''}
                      onChange={(e) => s.updatePerson(person.id, { birthday: e.target.value || null })}
                    />
                  )}
                </div>
              );
            })}
            <p className="muted small">Birthday → that child gets their birthday month.</p>
          </fieldset>
          <fieldset>
            <legend>Who gets which month</legend>
            <label className="check">
              <input type="radio" checked={cfg.assignment === 'smart'} onChange={() => set({ assignment: 'smart' })} />
              Smart — each child gets the months with their best, season-matching photos
            </label>
            <label className="check">
              <input type="radio" checked={cfg.assignment === 'rotate'} onChange={() => set({ assignment: 'rotate' })} />
              Take turns — in order
            </label>
          </fieldset>
          <fieldset>
            <legend>Photos</legend>
            <label className="check">
              <input type="checkbox" checked={cfg.matchSeason} onChange={(e) => set({ matchSeason: e.target.checked })} />
              Match the season (snow in January, beach in July)
            </label>
            <label className="check">
              <input type="checkbox" checked={cfg.preferRecent} onChange={(e) => set({ preferRecent: e.target.checked })} />
              Prefer recent photos
            </label>
            <label className="check">
              <input type="checkbox" checked={cfg.includeCover} onChange={(e) => set({ includeCover: e.target.checked })} />
              Cover page with everyone together
            </label>
            <label>
              Page format
              <select value={cfg.orientation} onChange={(e) => set({ orientation: e.target.value as Orientation })}>
                <option value="landscape">Landscape</option>
                <option value="portrait">Portrait</option>
                <option value="any">Any</option>
              </select>
            </label>
            <label className="check">
              <input type="checkbox" checked={cfg.weekStartsMonday} onChange={(e) => set({ weekStartsMonday: e.target.checked })} />
              Weeks start on Monday
            </label>
          </fieldset>
          {(Object.keys(cfg.overrides).length > 0 || Object.keys(cfg.pins).length > 0) && (
            <button type="button" className="linklike" onClick={() => set({ overrides: {}, pins: {} })}>
              Undo all my manual changes
            </button>
          )}
        </form>

        <div className="results">
          <div className="toolbar">
            <b>
              {cfg.title} {cfg.year}
            </b>
            <span className="spacer" />
            <button disabled={!plan || zipping != null} onClick={exportZip}>
              {zipping != null ? `Zipping… ${Math.round(zipping)}%` : 'Download photos (ZIP)'}
            </button>
            {!inClaude() && (
              <button disabled={!plan} onClick={print}>
                Print
              </button>
            )}
            <button className="primary" disabled={!plan || pdfing != null} onClick={exportPdf}>
              {pdfing ?? 'Download calendar (PDF)'}
            </button>
          </div>
          {saveError && <p className="warning">{saveError}</p>}
          {!childIds.length && <p className="muted">Tick at least one child.</p>}
          {plan?.warnings.map((w) => (
            <p key={w} className="warning">
              {w}
            </p>
          ))}
          <div className="months">
            {plan?.slots.map((slot) => (
              <MonthCard
                key={slot.slot}
                slot={slot}
                childIds={childIds}
                onWho={(who) => choose(slot.slot, who)}
                onPin={(key) => pin(slot.slot, key)}
                onView={setView}
                manualWho={cfg.overrides[slot.slot] != null}
              />
            ))}
          </div>
        </div>
      </div>
      {printing && plan && <CalendarPrint plan={plan} cfg={cfg} />}
      {view && <PhotoView photo={view} onClose={() => setView(null)} />}
    </section>
  );
}

function MonthCard({
  slot,
  childIds,
  onWho,
  onPin,
  onView,
  manualWho,
}: {
  slot: SlotPlan;
  childIds: string[];
  onWho: (who: string) => void;
  onPin: (key: string | null) => void;
  onView: (p: Photo) => void;
  manualWho: boolean;
}) {
  const s = useStore();
  const [more, setMore] = useState(false);
  const pick = slot.pick;
  return (
    <article className="month-card">
      <header>
        <h3>{slot.month == null ? 'Cover' : MONTHS[slot.month]}</h3>
        <select value={slot.who ?? ''} onChange={(e) => onWho(e.target.value)} className={manualWho ? 'manual' : ''}>
          {manualWho && <option value="">↺ automatic</option>}
          {childIds.map((id) => (
            <option key={id} value={id}>
              {s.displayName(id)}
            </option>
          ))}
          {childIds.length > 1 && <option value={EVERYONE}>Everyone together</option>}
        </select>
      </header>
      <div className="why muted small">{ASSIGNED_LABEL[slot.assignedBy]}</div>
      {pick ? (
        <button className="month-photo" onClick={() => onView(pick.photo)}>
          <img src={pick.photo.thumbUrl} alt="" />
          {slot.pinned && (
            <span
              className="pin"
              title="Chosen by you — click to let Clin Pic choose again"
              onClick={(e) => {
                e.stopPropagation();
                onPin(null);
              }}
            >
              📌
            </span>
          )}
        </button>
      ) : (
        <div className="month-photo empty">No matching photo</div>
      )}
      {pick && (
        <div className="small">
          <span className="muted">{formatDate(pick.photo.date)}</span>
          {pick.reasons.length > 0 && <> · {pick.reasons.slice(0, 3).join(' · ')}</>}
        </div>
      )}
      {slot.alternatives.length > 0 && (
        <>
          <div className="alts">
            {slot.alternatives.slice(0, more ? 12 : 4).map((c) => (
              <button key={c.photo.key} onClick={() => onPin(c.photo.key)} title={`Use this one (${formatDate(c.photo.date)})`}>
                <img src={c.photo.thumbUrl} alt="" loading="lazy" />
              </button>
            ))}
          </div>
          {slot.alternatives.length > 4 && (
            <button className="linklike small" onClick={() => setMore(!more)}>
              {more ? 'fewer' : `more alternatives (${slot.alternatives.length})`}
            </button>
          )}
        </>
      )}
    </article>
  );
}
