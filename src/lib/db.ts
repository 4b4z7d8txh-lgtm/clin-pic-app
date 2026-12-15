import { createStore, del, delMany, get, getMany, keys, set, setMany } from 'idb-keyval';
import type { Person, PhotoAnalysis } from './types.ts';

// Everything stays in this browser's IndexedDB. Nothing is uploaded anywhere.
const store = createStore('clin-pic', 'data');
const A = 'a:';

export const loadAnalyses = (fileKeys: string[]) =>
  getMany<PhotoAnalysis | undefined>(fileKeys.map((k) => A + k), store);

export const saveAnalyses = (items: PhotoAnalysis[]) =>
  setMany(items.map((a) => [A + a.key, a] as [string, PhotoAnalysis]), store);

export const loadPeople = async () => (await get<Person[]>('people', store)) ?? [];
export const savePeople = (people: Person[]) => set('people', people, store);

export const loadSetting = <T,>(name: string) => get<T>('s:' + name, store);
export const saveSetting = (name: string, value: unknown) => set('s:' + name, value, store);

export async function clearAll() {
  const all = await keys(store);
  await delMany(all, store);
  await del('people', store);
}
