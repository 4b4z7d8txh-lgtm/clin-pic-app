// Packs the face-detection / recognition model weights from @vladmandic/face-api
// into one JSON file per model (manifest + base64 weights) in public/models.
// JSON is served by every static host, including ones that refuse .bin files.
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const src = join(root, 'node_modules/@vladmandic/face-api/model');
const dest = join(root, 'public/models');
const models = ['ssd_mobilenetv1_model', 'face_landmark_68_model', 'face_recognition_model', 'face_expression_model'];

rmSync(dest, { recursive: true, force: true });
mkdirSync(dest, { recursive: true });
for (const name of models) {
  const manifest = JSON.parse(readFileSync(join(src, `${name}-weights_manifest.json`), 'utf8'));
  const weights = manifest.flatMap((g) => g.weights);
  const data = Buffer.concat(manifest.flatMap((g) => g.paths.map((p) => readFileSync(join(src, p))))).toString('base64');
  writeFileSync(join(dest, `${name}.json`), JSON.stringify({ weights, data }));
}
console.log(`packed ${models.length} models into public/models`);
