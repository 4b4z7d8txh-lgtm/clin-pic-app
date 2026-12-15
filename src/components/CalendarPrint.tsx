import { useEffect, useMemo, useState } from 'react';
import { EVERYONE, MONTHS, monthGrid, type CalendarPlan } from '../lib/calendar.ts';
import { useStore } from '../lib/store.ts';
import type { CalendarSettings } from './CalendarBuilder.tsx';

/**
 * Print layout: one page per month (plus cover). Only visible when printing.
 * Uses the full-resolution original files.
 */
export default function CalendarPrint({ plan, cfg }: { plan: CalendarPlan; cfg: CalendarSettings }) {
  const s = useStore();
  const urls = useMemo(() => {
    const m = new Map<number, string>();
    for (const slot of plan.slots) if (slot.pick) m.set(slot.slot, URL.createObjectURL(slot.pick.photo.file));
    return m;
  }, [plan]);
  useEffect(() => () => urls.forEach((u) => URL.revokeObjectURL(u)), [urls]);

  // open the print dialog once every photo has loaded
  const [loaded, setLoaded] = useState(0);
  useEffect(() => {
    if (loaded >= urls.size) {
      const t = setTimeout(() => window.print(), 100);
      return () => clearTimeout(t);
    }
  }, [loaded, urls.size]);

  const birthdays = cfg.childIds
    .map((id) => s.people.get(id))
    .filter((p) => p?.birthday)
    .map((p) => ({ name: p!.name, month: Number(p!.birthday!.slice(5, 7)) - 1, day: Number(p!.birthday!.slice(8, 10)) }));

  const weekdays = cfg.weekStartsMonday ? ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'] : ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
  const portrait = cfg.orientation === 'portrait';

  return (
    <div className={'print-root' + (portrait ? ' portrait' : '')}>
      <style>{`@page { size: A4 ${portrait ? 'portrait' : 'landscape'}; margin: 0; }`}</style>
      {plan.slots.map((slot) => {
        const url = urls.get(slot.slot);
        const img = url && <img src={url} alt="" onLoad={() => setLoaded((n) => n + 1)} onError={() => setLoaded((n) => n + 1)} />;
        if (slot.month == null) {
          return (
            <div className="page cover" key="cover">
              <div className="page-photo">{img}</div>
              <h1>
                {cfg.title} <span>{cfg.year}</span>
              </h1>
            </div>
          );
        }
        const m = slot.month;
        const who = slot.who === EVERYONE ? '' : s.people.get(slot.who ?? '')?.name ?? '';
        return (
          <div className="page" key={slot.slot}>
            <div className="page-photo">{img}</div>
            <div className="page-cal">
              <h2>
                {MONTHS[m]} <span>{cfg.year}</span>
                {who && <em>{who}</em>}
              </h2>
              <table>
                <thead>
                  <tr>
                    {weekdays.map((d) => (
                      <th key={d}>{d}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {monthGrid(cfg.year, m, cfg.weekStartsMonday).map((row, i) => (
                    <tr key={i}>
                      {row.map((d, j) => {
                        const bd = birthdays.filter((b) => b.month === m && b.day === d);
                        const dow = d ? new Date(cfg.year, m, d).getDay() : -1;
                        return (
                          <td key={j} className={dow === 0 ? 'sun' : ''}>
                            {d}
                            {bd.map((b) => (
                              <small key={b.name}>🎂 {b.name}</small>
                            ))}
                          </td>
                        );
                      })}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        );
      })}
    </div>
  );
}
