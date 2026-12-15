import { useEffect, useState } from 'react';
import { blobUrl, useStore } from '../lib/store.ts';
import type { Person, Photo } from '../lib/types.ts';

type Stat = { person: Person; count: number; cover: { photo: Photo; face: number } | null };

export default function People() {
  const s = useStore();
  const [selected, setSelected] = useState<string[]>([]);
  const [showRare, setShowRare] = useState(false);
  const [showHidden, setShowHidden] = useState(false);

  const stats = s.peopleStats();
  const visible = stats.filter((x) => !x.person.hidden);
  const named = visible.filter((x) => x.person.name);
  const unnamed = visible.filter((x) => !x.person.name && x.count >= 2);
  const rare = visible.filter((x) => !x.person.name && x.count < 2);
  const hidden = stats.filter((x) => x.person.hidden);

  const toggle = (id: string) => setSelected((sel) => (sel.includes(id) ? sel.filter((x) => x !== id) : [...sel, id]));
  const merge = () => {
    const chosen = stats.filter((x) => selected.includes(x.person.id));
    const target = chosen.find((x) => x.person.name) ?? [...chosen].sort((a, b) => b.count - a.count)[0];
    if (!target) return;
    s.merge(
      target.person.id,
      chosen.map((x) => x.person.id).filter((id) => id !== target.person.id),
    );
    setSelected([]);
  };

  const card = (x: Stat) => (
    <PersonCard key={x.person.id} stat={x} selected={selected.includes(x.person.id)} onSelect={() => toggle(x.person.id)} />
  );

  return (
    <section className="people">
      <p className="hint">
        Faces that look alike are grouped automatically. <b>Type a name</b> for each of your children and add their
        birthday — the calendar uses it to give each child their birthday month. If one child shows up in several
        groups (common with babies → toddlers), tick the groups and press <b>Merge</b>.
      </p>

      {selected.length > 0 && (
        <div className="mergebar">
          {selected.length} selected
          <button className="primary" disabled={selected.length < 2} onClick={merge}>
            Merge into one person
          </button>
          <button
            onClick={() => {
              selected.forEach((id) => s.updatePerson(id, { hidden: true }));
              setSelected([]);
            }}
          >
            Hide (strangers)
          </button>
          <button onClick={() => setSelected([])}>Cancel</button>
        </div>
      )}

      {named.length > 0 && (
        <>
          <h2>Named</h2>
          <div className="people-grid">{named.map(card)}</div>
        </>
      )}
      <h2>Not named yet</h2>
      {unnamed.length ? <div className="people-grid">{unnamed.map(card)}</div> : <p className="muted">Nobody left to name 🎉</p>}

      {rare.length > 0 && (
        <>
          <button className="linklike" onClick={() => setShowRare(!showRare)}>
            {showRare ? '▾' : '▸'} Seen only once ({rare.length})
          </button>
          {showRare && <div className="people-grid">{rare.map(card)}</div>}
        </>
      )}
      {hidden.length > 0 && (
        <>
          <br />
          <button className="linklike" onClick={() => setShowHidden(!showHidden)}>
            {showHidden ? '▾' : '▸'} Hidden ({hidden.length})
          </button>
          {showHidden && <div className="people-grid">{hidden.map(card)}</div>}
        </>
      )}
    </section>
  );
}

function PersonCard({ stat, selected, onSelect }: { stat: Stat; selected: boolean; onSelect: () => void }) {
  const s = useStore();
  const { person, count, cover } = stat;
  const [name, setName] = useState(person.name);
  const [open, setOpen] = useState(false);
  useEffect(() => setName(person.name), [person.name]);
  const suggestion = person.name ? null : s.suggestionFor(person.id);
  const commit = () => name.trim() !== person.name && s.updatePerson(person.id, { name: name.trim() });

  return (
    <div className={'person' + (selected ? ' selected' : '')}>
      <label className="pick" title="Select (to merge or hide)">
        <input type="checkbox" checked={selected} onChange={onSelect} />
      </label>
      <button className="avatar" onClick={() => setOpen(!open)} title="Show all faces">
        {cover?.photo.faces[cover.face]?.crop && <img src={blobUrl(cover.photo.faces[cover.face].crop!)} alt="" />}
      </button>
      <input
        className="name"
        placeholder={s.displayName(person.id) + ' – type a name'}
        value={name}
        onChange={(e) => setName(e.target.value)}
        onBlur={commit}
        onKeyDown={(e) => e.key === 'Enter' && (e.target as HTMLInputElement).blur()}
      />
      <div className="muted small">
        {count} photo{count === 1 ? '' : 's'}
      </div>
      {person.name && (
        <label className="small bday">
          🎂
          <input
            type="date"
            value={person.birthday ?? ''}
            onChange={(e) => s.updatePerson(person.id, { birthday: e.target.value || null })}
          />
        </label>
      )}
      {suggestion && (
        <button className="suggest small" onClick={() => s.merge(suggestion.person.id, [person.id])}>
          Is this {suggestion.person.name}? Merge
        </button>
      )}
      {person.hidden && (
        <button className="small" onClick={() => s.updatePerson(person.id, { hidden: false })}>
          Unhide
        </button>
      )}
      {open && <FaceStrip personId={person.id} />}
    </div>
  );
}

function FaceStrip({ personId }: { personId: string }) {
  const s = useStore();
  const faces: { photo: Photo; i: number }[] = [];
  for (const photo of s.sortedPhotos()) photo.faces.forEach((f, i) => f.personId === personId && faces.push({ photo, i }));
  return (
    <div className="facestrip">
      {faces.slice(0, 120).map(({ photo, i }) => (
        <div key={photo.key + i} className="face">
          {photo.faces[i].crop && <img src={blobUrl(photo.faces[i].crop!)} alt="" loading="lazy" />}
          <button title="Not this person" onClick={() => s.rejectFace(photo.key, i)}>
            ✕
          </button>
        </div>
      ))}
      {faces.length > 120 && <span className="muted small">+{faces.length - 120} more</span>}
    </div>
  );
}
