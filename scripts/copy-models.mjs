// Copies the face-detection / recognition model weights from the
// @vladmandic/face-api package into public/models so Vite serves them.
import { copyFileSync, mkdirSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const src = join(root, 'node_modules/@vladmandic/face-api/model');
const dest = join(root, 'public/models');
const wanted = ['ssd_mobilenetv1', 'face_landmark_68_model', 'face_recognition', 'face_expression'];

mkdirSync(dest, { recursive: true });
let n = 0;
for (const f of readdirSync(src)) {
  if (wanted.some((w) => f.startsWith(w)) && !f.includes('tiny')) {
    copyFileSync(join(src, f), join(dest, f));
    n++;
  }
}
console.log(`copied ${n} model files to public/models`);
