import { useSyncExternalStore } from 'react';
import { analyzeFile, fileKey, isImageFile, loadModels } from './analyze.ts';
import { clearAll, loadAnalyses, loadPeople, saveAnalyses, savePeople } from './db.ts';
import { FaceIndex, SUGGEST_DISTANCE, assignFaces, newId } from './people.ts';
import { ANALYSIS_VERSION, type Person, type Photo, type PhotoAnalysis } from './types.ts';

export interface Progress {
  total: number;
  done: number;
  failed: number;
  current: string | null;
}

class Store {
  photos = new Map<string, Photo>();
  people = new Map<string, Person>();
  progress: Progress = { total: 0, done: 0, failed: 0, current: null };
  models: 'idle' | 'loading' | 'ready' | 'error' = 'idle';
  error: string | null = null;
  version = 0;

  private listeners = new Set<() => void>();
  private index = new FaceIndex();
  private queue: File[] = [];
  private running = false;
  private dirtyPhotos = new Set<string>();
  private saveTimer: number | null = null;
  private emitQueued = false;
  private sortedCache: { v: number; list: Photo[] } | null = null;

  subscribe = (fn: () => void) => {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  };
  getVersion = () => this.version;

  emit() {
    if (this.emitQueued) return;
    this.emitQueued = true;
    requestAnimationFrame(() => {
      this.emitQueued = false;
      this.version++;
      this.listeners.forEach((l) => l());
    });
  }

  async init() {
    for (const p of await loadPeople()) this.people.set(p.id, p);
    this.emit();
  }

  /** Photos sorted by date (oldest first). */
  sortedPhotos(): Photo[] {
    if (this.sortedCache?.v === this.version) return this.sortedCache.list;
    const list = [...this.photos.values()].sort((a, b) => (a.date ?? 0) - (b.date ?? 0));
    this.sortedCache = { v: this.version, list };
    return list;
  }

  displayName(id: string | null | undefined): string {
    if (!id) return 'Unknown';
    const p = this.people.get(id);
    if (!p) return 'Unknown';
    if (p.name) return p.name;
    const n = [...this.people.values()].filter((x) => !x.name).sort((a, b) => a.createdAt - b.createdAt).indexOf(p);
    return `Person ${n + 1}`;
  }

  // ---------------------------------------------------------------- import

  async addFiles(files: Iterable<File>) {
    const fresh = [...files].filter((f) => isImageFile(f) && !this.photos.has(fileKey(f)));
    if (!fresh.length) return;
    const cached = await loadAnalyses(fresh.map(fileKey));
    const todo: File[] = [];
    fresh.forEach((file, i) => {
      const a = cached[i];
      if (a && a.version === ANALYSIS_VERSION) this.addPhoto(file, a, false);
      else todo.push(file);
    });
    // cached faces may belong to people that were merged/deleted meanwhile
    this.rebuildIndex();
    this.emit();
    if (todo.length) {
      this.queue.push(...todo);
      this.progress.total += todo.length;
      this.run();
    }
  }

  private addPhoto(file: File, a: PhotoAnalysis, assign: boolean) {
    const photo: Photo = { ...a, name: file.name, file, thumbUrl: URL.createObjectURL(a.thumb) };
    for (const f of photo.faces) if (f.personId && !this.people.has(f.personId)) f.personId = null;
    if (assign) this.assign(photo);
    this.photos.set(photo.key, photo);
  }

  private assign(photo: Photo) {
    const created = assignFaces(photo.faces, this.index, (id) => this.people.has(id) && !this.people.get(id)!.hidden);
    for (const p of created) this.people.set(p.id, p);
    if (created.length) this.savePeopleSoon();
  }

  private async run() {
    if (this.running) return;
    this.running = true;
    try {
      if (this.models !== 'ready') {
        this.models = 'loading';
        this.emit();
        await loadModels();
        this.models = 'ready';
      }
      while (this.queue.length) {
        const file = this.queue.shift()!;
        this.progress.current = file.name;
        this.emit();
        try {
          const a = await analyzeFile(file);
          this.addPhoto(file, a, true);
          this.dirtyPhotos.add(a.key);
          this.saveSoon();
        } catch (e) {
          console.warn('Could not analyse', file.name, e);
          this.progress.failed++;
        }
        this.progress.done++;
        this.emit();
      }
    } catch (e) {
      this.models = 'error';
      this.error = 'Could not load the face recognition models: ' + (e as Error).message;
    } finally {
      this.running = false;
      this.progress = { total: 0, done: 0, failed: this.progress.failed, current: null };
      this.emit();
    }
  }

  // --------------------------------------------------------------- people

  private rebuildIndex() {
    this.index.clear();
    for (const photo of this.photos.values())
      for (const f of photo.faces) if (f.personId && f.descriptor) this.index.add(f.personId, f.descriptor);
    // newly loaded photos with unassigned faces
    for (const photo of this.photos.values())
      if (photo.faces.some((f) => !f.personId && f.descriptor)) {
        this.assign(photo);
        this.dirtyPhotos.add(photo.key);
      }
    this.saveSoon();
  }

  updatePerson(id: string, patch: Partial<Person>) {
    const p = this.people.get(id);
    if (!p) return;
    this.people.set(id, { ...p, ...patch });
    this.savePeopleSoon();
    this.emit();
  }

  /** Move all faces of `sources` to `target`. */
  merge(targetId: string, sourceIds: string[]) {
    const target = this.people.get(targetId);
    if (!target) return;
    for (const sid of sourceIds) {
      if (sid === targetId) continue;
      const src = this.people.get(sid);
      if (src) {
        if (!target.name && src.name) target.name = src.name;
        if (!target.birthday && src.birthday) target.birthday = src.birthday;
      }
      this.people.delete(sid);
    }
    for (const photo of this.photos.values())
      for (const f of photo.faces)
        if (f.personId && sourceIds.includes(f.personId)) {
          f.personId = targetId;
          this.dirtyPhotos.add(photo.key);
        }
    this.index.clear();
    for (const photo of this.photos.values())
      for (const f of photo.faces) if (f.personId && f.descriptor) this.index.add(f.personId, f.descriptor);
    this.saveSoon();
    this.savePeopleSoon();
    this.emit();
  }

  /** "This face is not X" — the face gets its own new person. */
  rejectFace(photoKey: string, faceIndex: number) {
    const photo = this.photos.get(photoKey);
    const f = photo?.faces[faceIndex];
    if (!photo || !f || !f.personId) return;
    f.rejected = [...(f.rejected ?? []), f.personId];
    const p: Person = { id: newId(), name: '', birthday: null, hidden: false, createdAt: Date.now() };
    this.people.set(p.id, p);
    f.personId = p.id;
    if (f.descriptor) this.index.add(p.id, f.descriptor);
    this.dirtyPhotos.add(photo.key);
    this.saveSoon();
    this.savePeopleSoon();
    this.emit();
  }

  /** Assign a single face to an existing person by hand. */
  setFacePerson(photoKey: string, faceIndex: number, personId: string) {
    const photo = this.photos.get(photoKey);
    const f = photo?.faces[faceIndex];
    if (!photo || !f) return;
    f.personId = personId;
    if (f.descriptor) this.index.add(personId, f.descriptor);
    this.dirtyPhotos.add(photo.key);
    this.saveSoon();
    this.emit();
  }

  /** People with how many photos they appear in (only those in loaded photos). */
  peopleStats(): { person: Person; count: number; cover: { photo: Photo; face: number } | null }[] {
    const stats = new Map<string, { count: number; best: number; cover: { photo: Photo; face: number } | null }>();
    for (const photo of this.photos.values()) {
      photo.faces.forEach((f, i) => {
        if (!f.personId) return;
        let s = stats.get(f.personId);
        if (!s) stats.set(f.personId, (s = { count: 0, best: -1, cover: null }));
        s.count++;
        const q = f.box.w * (0.5 + f.sharpness) * (0.5 + f.happy);
        if (q > s.best) {
          s.best = q;
          s.cover = { photo, face: i };
        }
      });
    }
    return [...this.people.values()]
      .map((person) => ({ person, count: stats.get(person.id)?.count ?? 0, cover: stats.get(person.id)?.cover ?? null }))
      .filter((s) => s.count > 0)
      .sort((a, b) => Number(!!b.person.name) - Number(!!a.person.name) || b.count - a.count);
  }

  /** For an unnamed person: the named person they most likely are. */
  suggestionFor(id: string): { person: Person; similarity: number } | null {
    let best: { person: Person; dist: number } | null = null;
    for (const p of this.people.values()) {
      if (!p.name || p.id === id || p.hidden) continue;
      const dist = this.index.between(id, p.id);
      if (dist < SUGGEST_DISTANCE && (!best || dist < best.dist)) best = { person: p, dist };
    }
    return best ? { person: best.person, similarity: Math.round((1 - best.dist) * 100) } : null;
  }

  /** People that can be used for selections: named first, then frequent unnamed ones. */
  selectablePeople(): { person: Person; count: number }[] {
    return this.peopleStats()
      .filter((s) => !s.person.hidden && (s.person.name || s.count >= 3))
      .map(({ person, count }) => ({ person, count }));
  }

  async resetEverything() {
    await clearAll();
    for (const p of this.photos.values()) URL.revokeObjectURL(p.thumbUrl);
    this.photos.clear();
    this.people.clear();
    this.index.clear();
    this.queue = [];
    this.emit();
  }

  // --------------------------------------------------------------- saving

  private saveSoon() {
    if (this.saveTimer != null) return;
    this.saveTimer = window.setTimeout(() => {
      this.saveTimer = null;
      const items = [...this.dirtyPhotos].map((k) => this.photos.get(k)).filter(Boolean) as Photo[];
      this.dirtyPhotos.clear();
      void saveAnalyses(items.map(stripPhoto));
    }, 800);
  }

  private peopleTimer: number | null = null;
  private savePeopleSoon() {
    if (this.peopleTimer != null) return;
    this.peopleTimer = window.setTimeout(() => {
      this.peopleTimer = null;
      void savePeople([...this.people.values()]);
    }, 500);
  }
}

function stripPhoto(p: Photo): PhotoAnalysis {
  const { name: _n, file: _f, thumbUrl: _t, ...a } = p;
  return a;
}

export const store = new Store();

/** Re-render the component whenever the store changes. */
export function useStore(): Store {
  useSyncExternalStore(store.subscribe, store.getVersion);
  return store;
}

const blobUrls = new WeakMap<Blob, string>();
export function blobUrl(b: Blob): string {
  let u = blobUrls.get(b);
  if (!u) blobUrls.set(b, (u = URL.createObjectURL(b)));
  return u;
}
