import { useMemo, useState } from 'react';
import { formatDate } from '../lib/exportZip.ts';
import { useStore } from '../lib/store.ts';
import PhotoView from './PhotoView.tsx';

type Sort = 'new' | 'old' | 'best' | 'worst';

export default function Library() {
  const s = useStore();
  const [person, setPerson] = useState('');
  const [sort, setSort] = useState<Sort>('new');
  const [open, setOpen] = useState<number | null>(null);

  const people = s.selectablePeople();
  const list = useMemo(() => {
    let l = s.sortedPhotos();
    if (person === '__none') l = l.filter((p) => p.faces.length === 0);
    else if (person) l = l.filter((p) => p.faces.some((f) => f.personId === person));
    const q = (p: (typeof l)[number]) => p.sharpness * 0.6 + p.exposure * 0.4;
    if (sort === 'new') l = [...l].reverse();
    if (sort === 'best') l = [...l].sort((a, b) => q(b) - q(a));
    if (sort === 'worst') l = [...l].sort((a, b) => q(a) - q(b));
    return l;
  }, [s.version, person, sort]);

  return (
    <section>
      <div className="toolbar">
        <label>
          Show
          <select value={person} onChange={(e) => setPerson(e.target.value)}>
            <option value="">All photos</option>
            {people.map(({ person: p, count }) => (
              <option key={p.id} value={p.id}>
                {s.displayName(p.id)} ({count})
              </option>
            ))}
            <option value="__none">Photos without people</option>
          </select>
        </label>
        <label>
          Sort
          <select value={sort} onChange={(e) => setSort(e.target.value as Sort)}>
            <option value="new">Newest first</option>
            <option value="old">Oldest first</option>
            <option value="best">Best quality first</option>
            <option value="worst">Blurry / badly exposed first</option>
          </select>
        </label>
        <span className="muted">{list.length} photos</span>
      </div>
      <div className="grid">
        {list.map((p, i) => (
          <button key={p.key} className="thumb" onClick={() => setOpen(i)} title={p.name}>
            <img src={p.thumbUrl} alt="" loading="lazy" />
            <span className="thumb-meta">
              {formatDate(p.date)}
              {p.faces.length > 0 && <> · {p.faces.length} 👤</>}
            </span>
            {(p.sharpness < 0.3 || p.exposure < 0.35) && (
              <span className="flag" title="Blurry or badly exposed">
                !
              </span>
            )}
          </button>
        ))}
      </div>
      {open != null && list[open] && (
        <PhotoView
          photo={list[open]}
          onClose={() => setOpen(null)}
          onNav={(d) => setOpen((o) => (o == null ? o : Math.max(0, Math.min(list.length - 1, o + d))))}
        />
      )}
    </section>
  );
}
