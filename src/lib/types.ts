/** Normalised rectangle: all values are fractions (0..1) of the image size. */
export interface Box {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface FaceRec {
  box: Box;
  /** Detector confidence 0..1 */
  score: number;
  /** 128-d face embedding; null when the face is too small to identify reliably. */
  descriptor: Float32Array | null;
  /** Probability of a happy expression 0..1 */
  happy: number;
  /** 0 = closed, 1 = clearly open, null = face too small to tell */
  eyesOpen: number | null;
  /** Sharpness of the face region 0..1 */
  sharpness: number;
  /** Small JPEG crop of the face for the People page */
  crop: Blob | null;
  /** Which person this face belongs to (null = not identified) */
  personId: string | null;
  /** Person ids the user explicitly said this face is NOT */
  rejected?: string[];
}

/** Everything we learn about a photo. Cached in IndexedDB, keyed by `key`. */
export interface PhotoAnalysis {
  key: string;
  version: number;
  width: number;
  height: number;
  /** Capture time (ms since epoch) */
  date: number | null;
  dateSource: 'exif' | 'file';
  /** Global sharpness 0..1 */
  sharpness: number;
  /** 1 = well exposed, 0 = very dark / blown out */
  exposure: number;
  /** 64-bit difference hash as a '0'/'1' string, used to find near-duplicates */
  dhash: string;
  faces: FaceRec[];
  thumb: Blob;
}

export interface Photo extends PhotoAnalysis {
  name: string;
  file: File;
  thumbUrl: string;
}

export interface Person {
  id: string;
  /** Empty string = not named yet */
  name: string;
  /** 'YYYY-MM-DD' */
  birthday: string | null;
  /** Hidden people (strangers, background faces) are left out of selections */
  hidden: boolean;
  createdAt: number;
}

export type Orientation = 'any' | 'landscape' | 'portrait';

export const ANALYSIS_VERSION = 1;
