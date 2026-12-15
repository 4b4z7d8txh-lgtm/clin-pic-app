import { useEffect, useState } from 'react';
import { formatDate } from '../lib/exportZip.ts';
import { useStore } from '../lib/store.ts';
import type { Photo } from '../lib/types.ts';

/** Full-size photo with the recognised faces outlined; faces can be corrected here. */
export default function PhotoView({ photo, onClose, onNav }: { photo: Photo; onClose: () => void; onNav?: (d: number) => void }) {
  const s = useStore();
  const [url, setUrl] = useState<string | null>(null);
  const [editing, setEditing] = useState<number | null>(null);

  useEffect(() => {
    const u = URL.createObjectURL(photo.file);
    setUrl(u);
    setEditing(null);
    return () => URL.revokeObjectURL(u);
  }, [photo]);

  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
      if (e.key === 'ArrowRight') onNav?.(1);
      if (e.key === 'ArrowLeft') onNav?.(-1);
    };
    window.addEventListener('keydown', key);
    return () => window.removeEventListener('keydown', key);
  }, [onClose, onNav]);

  const people = s.peopleStats().filter((x) => !x.person.hidden);

  return (
    <div className="lightbox" onClick={onClose}>
      <div className="lb-inner" onClick={(e) => e.stopPropagation()}>
        <div className="lb-img">
          <img src={url ?? photo.thumbUrl} alt={photo.name} />
          {photo.faces.map((f, i) => (
            <button
              key={i}
              className={'facebox' + (f.personId ? '' : ' unknown')}
              style={{ left: `${f.box.x * 100}%`, top: `${f.box.y * 100}%`, width: `${f.box.w * 100}%`, height: `${f.box.h * 100}%` }}
              onClick={() => setEditing(editing === i ? null : i)}
              title="Click to correct"
            >
              <span>{f.personId ? s.displayName(f.personId) : '?'}</span>
            </button>
          ))}
        </div>
        <aside className="lb-side">
          <button className="close" onClick={onClose} aria-label="Close">
            ✕
          </button>
          <h3 title={photo.name}>{photo.name}</h3>
          <p className="muted">
            {formatDate(photo.date)}
            {photo.dateSource === 'file' && ' (file date)'} · {photo.width}×{photo.height}
          </p>
          <Meter label="Sharpness" v={photo.sharpness} />
          <Meter label="Exposure" v={photo.exposure} />
          {photo.faces.length > 0 && <h4>Faces</h4>}
          {photo.faces.map((f, i) => (
            <div key={i} className={'face-row' + (editing === i ? ' editing' : '')}>
              <button className="linklike" onClick={() => setEditing(editing === i ? null : i)}>
                {f.personId ? s.displayName(f.personId) : f.descriptor ? 'Unknown' : 'Too small to identify'}
              </button>
              <span className="muted small">
                {f.happy > 0.7 ? '😊 ' : ''}
                {f.eyesOpen != null && f.eyesOpen < 0.35 ? '😑 ' : ''}
              </span>
              {editing === i && (
                <div className="face-edit">
                  <select
                    value=""
                    onChange={(e) => {
                      if (e.target.value) s.setFacePerson(photo.key, i, e.target.value);
                      setEditing(null);
                    }}
                  >
                    <option value="">This is…</option>
                    {people.map(({ person }) => (
                      <option key={person.id} value={person.id}>
                        {s.displayName(person.id)}
                      </option>
                    ))}
                  </select>
                  {f.personId && (
                    <button
                      className="small"
                      onClick={() => {
                        s.rejectFace(photo.key, i);
                        setEditing(null);
                      }}
                    >
                      Not {s.displayName(f.personId)}
                    </button>
                  )}
                </div>
              )}
            </div>
          ))}
          {onNav && (
            <div className="lb-nav">
              <button onClick={() => onNav(-1)}>← Prev</button>
              <button onClick={() => onNav(1)}>Next →</button>
            </div>
          )}
        </aside>
      </div>
    </div>
  );
}

export function Meter({ label, v }: { label: string; v: number }) {
  return (
    <div className="meter">
      <span>{label}</span>
      <div>
        <i style={{ width: `${Math.round(v * 100)}%`, background: v > 0.6 ? 'var(--good)' : v > 0.35 ? 'var(--warn)' : 'var(--bad)' }} />
      </div>
    </div>
  );
}
