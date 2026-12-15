import { useEffect, useState } from 'react';
import CalendarBuilder from './components/CalendarBuilder.tsx';
import ImportButtons, { useWindowDrop } from './components/ImportButtons.tsx';
import Library from './components/Library.tsx';
import People from './components/People.tsx';
import Preselect from './components/Preselect.tsx';
import { useStore } from './lib/store.ts';

type Tab = 'library' | 'people' | 'preselect' | 'calendar';
const TABS: { id: Tab; label: string }[] = [
  { id: 'library', label: 'Library' },
  { id: 'people', label: 'People' },
  { id: 'preselect', label: 'Preselection' },
  { id: 'calendar', label: 'Photo calendar' },
];

export default function App() {
  const s = useStore();
  const [tab, setTab] = useState<Tab>(() => (location.hash.slice(1) as Tab) || 'library');
  const dragging = useWindowDrop((files) => s.addFiles(files));
  useEffect(() => {
    history.replaceState(null, '', '#' + tab);
  }, [tab]);

  const { total, done, current } = s.progress;
  const busy = total > 0;

  return (
    <div className="app">
      <header className="topbar no-print">
        <div className="brand">
          <span className="logo" aria-hidden>
            ◉
          </span>
          Clin Pic
        </div>
        <nav className="tabs">
          {TABS.map((t) => (
            <button key={t.id} className={tab === t.id ? 'tab active' : 'tab'} onClick={() => setTab(t.id)}>
              {t.label}
              {t.id === 'library' && s.photos.size > 0 && <span className="count">{s.photos.size}</span>}
            </button>
          ))}
        </nav>
        <ImportButtons compact />
      </header>

      {(busy || s.models === 'loading') && (
        <div className="progress no-print" role="status">
          <div className="bar" style={{ width: `${total ? (done / total) * 100 : 5}%` }} />
          <span>
            {s.models === 'loading'
              ? 'Loading face recognition (first time only)…'
              : `Analysing ${done + 1} of ${total}: ${current ?? ''}`}
          </span>
        </div>
      )}
      {s.error && <div className="error no-print">{s.error}</div>}

      <main>
        {s.photos.size === 0 && !busy ? (
          <Welcome />
        ) : tab === 'library' ? (
          <Library />
        ) : tab === 'people' ? (
          <People />
        ) : tab === 'preselect' ? (
          <Preselect onCalendar={() => setTab('calendar')} />
        ) : (
          <CalendarBuilder onPeople={() => setTab('people')} />
        )}
      </main>

      {dragging && <div className="drop-overlay">Drop photos or folders to add them</div>}
    </div>
  );
}

function Welcome() {
  return (
    <section className="welcome">
      <h1>Find your best photos, fast.</h1>
      <p>
        Add a folder of photos. Clin Pic recognises the people in them, rates sharpness, smiles and open eyes, and
        then builds preselections for you — like a <strong>photo calendar of your children</strong> with the right child
        and a matching-season photo for every month.
      </p>
      <ImportButtons />
      <ul className="steps">
        <li>
          <b>1 · Add photos</b> JPEG, PNG or WebP. Pick a whole folder or drag & drop.
        </li>
        <li>
          <b>2 · Name people</b> Faces are grouped automatically — just type each child's name.
        </li>
        <li>
          <b>3 · Preselect</b> Choose criteria or the calendar template and download the picks.
        </li>
      </ul>
      <p className="privacy">
        🔒 Everything runs in your browser. Your photos are never uploaded — not even to us.
      </p>
    </section>
  );
}
