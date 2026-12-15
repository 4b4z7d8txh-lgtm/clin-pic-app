import { createStore, del, delMany, get, getMany, keys, set, setMany } from 'idb-keyval';
import type { Person, PhotoAnalysis } from './types.ts';

// Everything stays in this browser's IndexedDB. Nothing is uploaded anywhere.
// If storage is unavailable (private mode, sandboxed viewer) the app still works,
// it just forgets everything when the page is closed.
let store: ReturnType<typeof createStore> | null = null;
try {
  store = typeof indexedDB === 'undefined' ? null : createStore('clin-pic', 'data');
} catch {
  store = null;
}
async function safe<T>(fn: (s: ReturnType<typeof createStore>) => Promise<T>, fallback: T): Promise<T> {
  if (!store) return fallback;
  try {
    return await fn(store);
  } catch (e) {
    console.warn('Storage unavailable', e);
    return fallback;
  }
}
const A = 'a:';

const none = (n: number) => new Array<undefined>(n).fill(undefined);

export const loadAnalyses = (fileKeys: string[]) =>
  safe((s) => getMany<PhotoAnalysis | undefined>(fileKeys.map((k) => A + k), s), none(fileKeys.length));

export const saveAnalyses = (items: PhotoAnalysis[]) =>
  safe((s) => setMany(items.map((a) => [A + a.key, a] as [string, PhotoAnalysis]), s), undefined);

export const loadPeople = () => safe(async (s) => (await get<Person[]>('people', s)) ?? [], [] as Person[]);
export const savePeople = (people: Person[]) => safe((s) => set('people', people, s), undefined);

export const loadSetting = <T,>(name: string) => safe((s) => get<T>('s:' + name, s), undefined);
export const saveSetting = (name: string, value: unknown) => safe((s) => set('s:' + name, value, s), undefined);

export const clearAll = () =>
  safe(async (s) => {
    await delMany(await keys(s), s);
    await del('people', s);
  }, undefined);
