import { jsPDF } from 'jspdf';
import { EVERYONE, MONTHS, monthGrid, type CalendarPlan } from './calendar.ts';
import type { Person } from './types.ts';

export interface PdfSettings {
  year: number;
  title: string;
  orientation: 'any' | 'landscape' | 'portrait';
  weekStartsMonday: boolean;
  childIds: string[];
}

const INK: [number, number, number] = [29, 31, 36];
const MUTED: [number, number, number] = [120, 124, 132];
const ACCENT: [number, number, number] = [45, 91, 215];
const RED: [number, number, number] = [200, 60, 50];

/** Crop the photo to the frame (like CSS object-fit: cover) at print resolution. */
async function framedJpeg(file: File, wMm: number, hMm: number): Promise<string> {
  const bmp = await createImageBitmap(file);
  const W = Math.round(Math.min(2400, (wMm / 25.4) * 220));
  const H = Math.round((W * hMm) / wMm);
  const c = document.createElement('canvas');
  c.width = W;
  c.height = H;
  const ctx = c.getContext('2d')!;
  const scale = Math.max(W / bmp.width, H / bmp.height);
  const sw = W / scale,
    sh = H / scale;
  // keep a bit more of the top: faces are usually in the upper part
  const sx = (bmp.width - sw) / 2,
    sy = Math.max(0, (bmp.height - sh) * 0.4);
  ctx.drawImage(bmp, sx, sy, sw, sh, 0, 0, W, H);
  bmp.close();
  return c.toDataURL('image/jpeg', 0.88);
}

export async function calendarPdf(
  plan: CalendarPlan,
  cfg: PdfSettings,
  people: Map<string, Person>,
  onProgress?: (done: number, total: number) => void,
): Promise<Blob> {
  const portrait = cfg.orientation === 'portrait';
  const doc = new jsPDF({ orientation: portrait ? 'portrait' : 'landscape', unit: 'mm', format: 'a4' });
  const PW = portrait ? 210 : 297;
  const PH = portrait ? 297 : 210;
  const M = 12;
  const days = cfg.weekStartsMonday ? ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'] : ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
  const birthdays = cfg.childIds
    .map((id) => people.get(id))
    .filter((p): p is Person => !!p?.birthday)
    .map((p) => ({ name: p.name, month: Number(p.birthday!.slice(5, 7)) - 1, day: Number(p.birthday!.slice(8, 10)) }));

  let first = true;
  let done = 0;
  for (const slot of plan.slots) {
    if (!first) doc.addPage();
    first = false;

    const isCover = slot.month == null;
    const photoH = isCover ? PH - 2 * M - 26 : portrait ? 168 : 128;
    const photoW = PW - 2 * M;
    if (slot.pick) {
      try {
        doc.addImage(await framedJpeg(slot.pick.photo.file, photoW, photoH), 'JPEG', M, M, photoW, photoH, undefined, 'FAST');
      } catch (e) {
        console.warn('Could not add photo', e);
      }
    }
    onProgress?.(++done, plan.slots.length);

    if (isCover) {
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(32);
      doc.setTextColor(...INK);
      const t = `${cfg.title} `;
      const tw = doc.getTextWidth(t);
      doc.setFont('helvetica', 'normal');
      const yw = doc.getTextWidth(String(cfg.year));
      const x = (PW - tw - yw) / 2;
      const y = PH - M - 8;
      doc.setFont('helvetica', 'bold');
      doc.text(t, x, y);
      doc.setFont('helvetica', 'normal');
      doc.setTextColor(...MUTED);
      doc.text(String(cfg.year), x + tw, y);
      continue;
    }

    const m = slot.month!;
    const top = M + photoH + 8;
    const who = slot.who && slot.who !== EVERYONE ? people.get(slot.who)?.name ?? '' : '';

    // month name block
    doc.setTextColor(...INK);
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(26);
    doc.text(MONTHS[m], M, top + 9);
    doc.setFont('helvetica', 'normal');
    doc.setFontSize(13);
    doc.setTextColor(...MUTED);
    doc.text(String(cfg.year), M, top + 16);
    if (who) {
      doc.setTextColor(...ACCENT);
      doc.setFontSize(12);
      doc.text(who, M, top + 23);
    }

    // day grid
    const gx = portrait ? M : M + 70;
    const gy = portrait ? top + 30 : top;
    const gw = PW - M - gx;
    const cw = gw / 7;
    const rows = monthGrid(cfg.year, m, cfg.weekStartsMonday);
    const rh = Math.min(9, (PH - M - gy - 6) / rows.length);
    doc.setFontSize(9);
    doc.setTextColor(...MUTED);
    days.forEach((d, i) => doc.text(d, gx + i * cw + 1.5, gy + 4));
    doc.setDrawColor(221, 221, 221);
    doc.setLineWidth(0.3);
    rows.forEach((row, r) => {
      const y = gy + 6 + r * rh;
      doc.line(gx, y, gx + gw, y);
      row.forEach((d, i) => {
        if (!d) return;
        const sunday = new Date(cfg.year, m, d).getDay() === 0;
        doc.setFontSize(11);
        doc.setTextColor(...(sunday ? RED : INK));
        doc.text(String(d), gx + i * cw + 1.5, y + 4.5);
        const bd = birthdays.filter((b) => b.month === m && b.day === d);
        if (bd.length) {
          doc.setFontSize(6.5);
          doc.setTextColor(...ACCENT);
          doc.text(bd.map((b) => b.name).join(', '), gx + i * cw + 7, y + 4.3, { maxWidth: cw - 8 });
        }
      });
    });
  }
  return doc.output('blob');
}
