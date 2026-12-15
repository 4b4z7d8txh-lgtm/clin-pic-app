import JSZip from 'jszip';
import type { Photo } from './types.ts';

export interface ExportItem {
  photo: Photo;
  /** File name without extension, e.g. "03-March-Emma" */
  name: string;
}

const safe = (s: string) => s.replace(/[\\/:*?"<>|]+/g, '_').trim();

/** Zip the ORIGINAL files (full quality), renamed, and download them. */
export async function downloadZip(items: ExportItem[], zipName: string, onProgress?: (pct: number) => void) {
  const zip = new JSZip();
  const used = new Set<string>();
  for (const { photo, name } of items) {
    const ext = photo.name.includes('.') ? photo.name.slice(photo.name.lastIndexOf('.')) : '.jpg';
    let fname = safe(name) + ext;
    for (let i = 2; used.has(fname); i++) fname = `${safe(name)} (${i})${ext}`;
    used.add(fname);
    zip.file(fname, photo.file);
  }
  const blob = await zip.generateAsync({ type: 'blob', compression: 'STORE' }, (m) => onProgress?.(m.percent));
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = safe(zipName) + '.zip';
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 60_000);
}

export function formatDate(ms: number | null): string {
  if (ms == null) return 'unknown date';
  return new Date(ms).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
}
