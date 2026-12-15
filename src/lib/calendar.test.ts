import assert from 'node:assert/strict';
import { test } from 'node:test';
import { EVERYONE, hungarian, monthGrid, planCalendar, type CalendarOptions } from './calendar.ts';
import { monthFit, pickDiverse, scoreForPeople } from './scoring.ts';
import type { FaceRec, Person, Photo } from './types.ts';

let seq = 0;
function face(personId: string | null, w = 0.2, happy = 0.9): FaceRec {
  return { box: { x: 0.3, y: 0.2, w, h: w * 1.3 }, score: 0.95, descriptor: null, happy, eyesOpen: 1, sharpness: 0.8, crop: null, personId };
}
function photo(month: number, faces: FaceRec[], opts: Partial<Photo> = {}): Photo {
  const n = seq++;
  // unique dhash per photo so nothing is considered a duplicate
  let x = (n + 1) * 2654435761;
  let dhash = '';
  for (let i = 0; i < 64; i++) {
    x = (x * 1103515245 + 12345) % 2147483648;
    dhash += x > 1073741824 ? '1' : '0';
  }
  return {
    key: 'k' + n,
    name: `p${n}.jpg`,
    file: null as unknown as File,
    thumbUrl: '',
    thumb: null as unknown as Blob,
    version: 1,
    width: 1600,
    height: 1067,
    date: new Date(2025, month, 3 + (n % 20), 12).getTime() + n * 60_000,
    dateSource: 'exif',
    sharpness: 0.8,
    exposure: 0.9,
    dhash,
    faces,
    ...opts,
  };
}
const person = (id: string, birthday: string | null = null): Person => ({ id, name: id, birthday, hidden: false, createdAt: 0 });

const base = (o: Partial<CalendarOptions>): CalendarOptions => ({
  childIds: ['emma', 'leo'],
  people: [person('emma'), person('leo')],
  orientation: 'landscape',
  matchSeason: true,
  preferRecent: false,
  assignment: 'smart',
  includeCover: false,
  overrides: {},
  pins: {},
  ...o,
});

test('scoreForPeople requires the person and prefers solo, smiling close-ups', () => {
  const solo = photo(0, [face('emma', 0.3)]);
  const group = photo(0, [face('emma', 0.1, 0.2), face('x', 0.1), face('y', 0.1)]);
  const other = photo(0, [face('leo')]);
  assert.equal(scoreForPeople(other, ['emma']), null);
  assert.ok(scoreForPeople(solo, ['emma'])!.score > scoreForPeople(group, ['emma'])!.score);
  assert.equal(scoreForPeople(group, ['emma'], { mode: 'only' }), null);
  assert.equal(scoreForPeople(photo(0, [face('emma')]), ['emma', 'leo'], { mode: 'all' }), null);
});

test('monthFit is circular', () => {
  assert.equal(monthFit(new Date(2025, 0, 5).getTime(), 0), 1);
  assert.equal(monthFit(new Date(2025, 11, 5).getTime(), 0), 0.6);
  assert.equal(monthFit(new Date(2025, 6, 5).getTime(), 0), 0);
});

test('calendar puts each child in months where they have photos from that month', () => {
  // Emma has photos from Jan-Jun, Leo from Jul-Dec
  const photos: Photo[] = [];
  for (let m = 0; m < 6; m++) photos.push(photo(m, [face('emma')]), photo(m, [face('emma')]));
  for (let m = 6; m < 12; m++) photos.push(photo(m, [face('leo')]), photo(m, [face('leo')]));
  const plan = planCalendar(photos, base({}));
  assert.equal(plan.slots.length, 12);
  for (const s of plan.slots) {
    assert.equal(s.who, s.month! < 6 ? 'emma' : 'leo', `month ${s.month}`);
    assert.equal(new Date(s.pick!.photo.date!).getMonth(), s.month);
  }
  // every photo used at most once
  const keys = plan.slots.map((s) => s.pick!.photo.key);
  assert.equal(new Set(keys).size, keys.length);
});

test('balanced split, birthdays and manual overrides win', () => {
  const photos: Photo[] = [];
  for (let m = 0; m < 12; m++) photos.push(photo(m, [face('emma')]), photo(m, [face('leo')]), photo(m, [face('mia')]));
  const people = [person('emma', '2019-03-14'), person('leo', '2021-03-02'), person('mia', '2022-10-01')];
  const plan = planCalendar(photos, base({ childIds: ['emma', 'leo', 'mia'], people, overrides: { 5: 'leo' } }));
  const who = plan.slots.map((s) => s.who);
  assert.equal(who[2], 'emma', 'March: first birthday child'); // Leo also born in March, Emma listed first
  assert.equal(who[9], 'mia', 'October: Mia birthday');
  assert.equal(who[4], 'leo', 'May: manual override');
  for (const id of ['emma', 'leo', 'mia']) assert.equal(who.filter((w) => w === id).length, 4, id);
});

test('rotation avoids the same child twice in a row', () => {
  const photos: Photo[] = [];
  for (let m = 0; m < 12; m++) photos.push(photo(m, [face('emma')]), photo(m, [face('leo')]));
  const plan = planCalendar(photos, base({ assignment: 'rotate' }));
  const who = plan.slots.map((s) => s.who);
  for (let i = 1; i < 12; i++) assert.notEqual(who[i], who[i - 1]);
});

test('cover uses a photo with everyone together; pins are respected', () => {
  const photos: Photo[] = [];
  for (let m = 0; m < 12; m++) photos.push(photo(m, [face('emma')]), photo(m, [face('leo')]));
  const together = photo(4, [face('emma'), face('leo')]);
  photos.push(together);
  const pinned = photos[7];
  const plan = planCalendar(photos, base({ includeCover: true, pins: { 1: pinned.key } }));
  assert.equal(plan.slots[0].who, EVERYONE);
  assert.equal(plan.slots[0].pick!.photo, together);
  assert.equal(plan.slots[1].pick!.photo, pinned);
  assert.ok(plan.slots[1].pinned);
});

test('warns about children without photos', () => {
  const plan = planCalendar([photo(0, [face('emma')])], base({}));
  assert.ok(plan.warnings.some((w) => w.includes('leo')));
});

test('pickDiverse round-robins across groups', () => {
  const items = [0, 0, 0, 1, 2].map((m, i) => ({ photo: photo(m, []), score: 1 - i * 0.1, m }));
  const out = pickDiverse(items, 3, { groupOf: (x) => String(x.m) });
  assert.deepEqual(out.map((x) => x.m).sort(), [0, 1, 2]);
});

test('monthGrid', () => {
  const g = monthGrid(2027, 0, true); // 1 Jan 2027 is a Friday
  assert.deepEqual(g[0], [null, null, null, null, 1, 2, 3]);
  assert.equal(g.flat().filter(Boolean).length, 31);
});

test('overlapping date ranges: nobody gets a month they have no photos near', () => {
  // Emma: Jan–Sep, Leo: Apr–Dec, and Leo's photos are nicer overall
  const photos: Photo[] = [];
  for (let m = 0; m <= 8; m++) photos.push(photo(m, [face('emma', 0.15, 0.4)]));
  for (let m = 3; m <= 11; m++) photos.push(photo(m, [face('leo', 0.3, 0.95)]));
  const who = planCalendar(photos, base({})).slots.map((s) => s.who);
  assert.deepEqual(who.slice(0, 3), ['emma', 'emma', 'emma']);
  assert.deepEqual(who.slice(9), ['leo', 'leo', 'leo']);
  assert.equal(who.filter((w) => w === 'emma').length, 6);
});

test('hungarian finds the optimal assignment', () => {
  const cost = [
    [4, 1, 3],
    [2, 0, 5],
    [3, 2, 2],
  ];
  const a = hungarian(cost);
  assert.equal(a.reduce((s, j, i) => s + cost[i][j], 0), 5);
});
