import * as faceapi from '@vladmandic/face-api';
import exifr from 'exifr';
import { clamp01 } from './scoring.ts';
import { ANALYSIS_VERSION, type FaceRec, type PhotoAnalysis } from './types.ts';

const ANALYSIS_SIZE = 1280;
const THUMB_SIZE = 400;
/** Faces narrower than this (pixels at analysis size) are too small to identify. */
const MIN_ID_FACE_PX = 36;

let modelsPromise: Promise<void> | null = null;

export function loadModels(): Promise<void> {
  if (!modelsPromise) {
    modelsPromise = (async () => {
      const tf = faceapi.tf as unknown as { setBackend(b: string): Promise<boolean>; ready(): Promise<void> };
      let ok = false;
      try {
        ok = await tf.setBackend('webgl');
      } catch {
        ok = false;
      }
      if (!ok) await tf.setBackend('cpu');
      await tf.ready();
      const base = new URL('models/', new URL(import.meta.env.BASE_URL, location.href)).href;
      await Promise.all([
        loadNet(faceapi.nets.ssdMobilenetv1, base + 'ssd_mobilenetv1_model.json'),
        loadNet(faceapi.nets.faceLandmark68Net, base + 'face_landmark_68_model.json'),
        loadNet(faceapi.nets.faceRecognitionNet, base + 'face_recognition_model.json'),
        loadNet(faceapi.nets.faceExpressionNet, base + 'face_expression_model.json'),
      ]);
    })();
    modelsPromise.catch(() => (modelsPromise = null));
  }
  return modelsPromise;
}

/** Load a model packed by scripts/copy-models.mjs (weight specs + base64 data in one JSON file). */
async function loadNet(net: { loadFromWeightMap(m: unknown): void }, url: string) {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  const { weights, data } = (await res.json()) as { weights: unknown[]; data: string };
  const bin = Uint8Array.from(atob(data), (c) => c.charCodeAt(0));
  const tf = faceapi.tf as unknown as { io: { decodeWeights(d: ArrayBuffer, s: unknown[]): unknown } };
  net.loadFromWeightMap(tf.io.decodeWeights(bin.buffer, weights));
}

export function fileKey(f: File): string {
  return `${f.name}|${f.size}|${f.lastModified}`;
}

export function isImageFile(f: File): boolean {
  return /^image\/(jpeg|png|webp|gif|avif|bmp)$/.test(f.type) || /\.(jpe?g|png|webp|avif|bmp)$/i.test(f.name);
}

function canvas(w: number, h: number): HTMLCanvasElement {
  const c = document.createElement('canvas');
  c.width = Math.max(1, Math.round(w));
  c.height = Math.max(1, Math.round(h));
  return c;
}

function ctx2d(c: HTMLCanvasElement) {
  return c.getContext('2d', { willReadFrequently: true })!;
}

function toBlob(c: HTMLCanvasElement, quality = 0.82): Promise<Blob> {
  return new Promise((res, rej) => c.toBlob((b) => (b ? res(b) : rej(new Error('encode failed'))), 'image/jpeg', quality));
}

function gray(c: HTMLCanvasElement): Float32Array {
  const { data } = ctx2d(c).getImageData(0, 0, c.width, c.height);
  const g = new Float32Array(c.width * c.height);
  for (let i = 0, j = 0; i < data.length; i += 4, j++) g[j] = 0.299 * data[i] + 0.587 * data[i + 1] + 0.114 * data[i + 2];
  return g;
}

/** Variance of the Laplacian — the classic "is it in focus" measure — mapped to 0..1. */
function sharpnessOf(g: Float32Array, w: number, h: number): number {
  let sum = 0,
    sum2 = 0,
    n = 0;
  for (let y = 1; y < h - 1; y++) {
    for (let x = 1; x < w - 1; x++) {
      const i = y * w + x;
      const l = g[i - w] + g[i + w] + g[i - 1] + g[i + 1] - 4 * g[i];
      sum += l;
      sum2 += l * l;
      n++;
    }
  }
  if (!n) return 0;
  const variance = sum2 / n - (sum / n) ** 2;
  return clamp01((Math.log10(variance + 1) - 1.2) / 1.6);
}

function exposureOf(g: Float32Array): number {
  let mean = 0,
    clipped = 0;
  for (const v of g) {
    mean += v;
    if (v < 8 || v > 248) clipped++;
  }
  mean /= g.length * 255;
  const clipShare = clipped / g.length;
  return clamp01(1 - Math.max(0, Math.abs(mean - 0.5) - 0.15) * 2.5 - Math.max(0, clipShare - 0.15) * 2);
}

function dhashOf(src: CanvasImageSource): string {
  const c = canvas(9, 8);
  ctx2d(c).drawImage(src, 0, 0, 9, 8);
  const g = gray(c);
  let bits = '';
  for (let y = 0; y < 8; y++) for (let x = 0; x < 8; x++) bits += g[y * 9 + x] < g[y * 9 + x + 1] ? '1' : '0';
  return bits;
}

/** Eye aspect ratio from the 6 landmark points of one eye. */
function ear(p: { x: number; y: number }[]): number {
  const d = (a: { x: number; y: number }, b: { x: number; y: number }) => Math.hypot(a.x - b.x, a.y - b.y);
  return (d(p[1], p[5]) + d(p[2], p[4])) / (2 * d(p[0], p[3]) || 1);
}

async function readDate(file: File): Promise<{ date: number | null; source: 'exif' | 'file' }> {
  try {
    const tags = await exifr.parse(file, ['DateTimeOriginal', 'CreateDate', 'DateTimeDigitized']);
    const d: unknown = tags?.DateTimeOriginal ?? tags?.CreateDate ?? tags?.DateTimeDigitized;
    if (d instanceof Date && !isNaN(d.getTime())) return { date: d.getTime(), source: 'exif' };
  } catch {
    /* no EXIF */
  }
  return { date: file.lastModified || null, source: 'file' };
}

export async function analyzeFile(file: File): Promise<PhotoAnalysis> {
  await loadModels();
  const bitmap = await createImageBitmap(file);
  try {
    const W = bitmap.width,
      H = bitmap.height;
    const scale = Math.min(1, ANALYSIS_SIZE / Math.max(W, H));
    const work = canvas(W * scale, H * scale);
    const wctx = ctx2d(work);
    wctx.drawImage(bitmap, 0, 0, work.width, work.height);

    const tscale = Math.min(1, THUMB_SIZE / Math.max(W, H));
    const thumbC = canvas(W * tscale, H * tscale);
    ctx2d(thumbC).drawImage(work, 0, 0, thumbC.width, thumbC.height);
    const thumb = await toBlob(thumbC, 0.8);

    const ms = Math.min(1, 512 / Math.max(work.width, work.height));
    const small = canvas(work.width * ms, work.height * ms);
    ctx2d(small).drawImage(work, 0, 0, small.width, small.height);
    const g = gray(small);
    const sharpness = sharpnessOf(g, small.width, small.height);
    const exposure = exposureOf(g);
    const dhash = dhashOf(small);

    const detections = await faceapi
      .detectAllFaces(work, new faceapi.SsdMobilenetv1Options({ minConfidence: 0.5, maxResults: 40 }))
      .withFaceLandmarks()
      .withFaceExpressions()
      .withFaceDescriptors();

    const faces: FaceRec[] = [];
    for (const det of detections) {
      const b = det.detection.box;
      const box = {
        x: Math.max(0, b.x / work.width),
        y: Math.max(0, b.y / work.height),
        w: Math.min(1, b.width / work.width),
        h: Math.min(1, b.height / work.height),
      };
      // square crop around the face with a bit of margin
      const side = Math.max(b.width, b.height) * 1.5;
      const cx = b.x + b.width / 2,
        cy = b.y + b.height / 2;
      const faceC = canvas(128, 128);
      ctx2d(faceC).drawImage(work, cx - side / 2, cy - side / 2, side, side, 0, 0, 128, 128);
      const tight = canvas(96, 96);
      ctx2d(tight).drawImage(work, b.x, b.y, b.width, b.height, 0, 0, 96, 96);
      const faceSharp = sharpnessOf(gray(tight), 96, 96);

      let eyesOpen: number | null = null;
      if (b.width >= 70) {
        const e = (ear(det.landmarks.getLeftEye()) + ear(det.landmarks.getRightEye())) / 2;
        eyesOpen = clamp01((e - 0.16) / 0.09);
      }
      faces.push({
        box,
        score: det.detection.score,
        descriptor: b.width >= MIN_ID_FACE_PX && det.detection.score >= 0.6 ? det.descriptor : null,
        happy: det.expressions.happy ?? 0,
        eyesOpen,
        sharpness: faceSharp,
        crop: await toBlob(faceC, 0.8),
        personId: null,
      });
    }

    const { date, source } = await readDate(file);
    return {
      key: fileKey(file),
      version: ANALYSIS_VERSION,
      width: W,
      height: H,
      date,
      dateSource: source,
      sharpness,
      exposure,
      dhash,
      faces,
      thumb,
    };
  } finally {
    bitmap.close();
  }
}
