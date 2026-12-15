# Clin Pic

A web app that helps you find your best photos and build **preselections** from them — for example a
**photo calendar of your children** where the app picks the right child and a matching-season photo
for every month.

Everything runs in the browser. Photos are **never uploaded**: face recognition, quality checks and
storage all happen on your own device.

## What it does

| Page | |
| --- | --- |
| **Library** | Add a folder (or drag & drop). Every photo is analysed: faces, who they are, smile, open eyes, sharpness, exposure, capture date (EXIF). Click a photo to see recognised faces and correct them. |
| **People** | Faces are grouped automatically. Type each child's name and birthday. Merge groups that are the same person (common for babies → toddlers), hide strangers, or remove a wrong face. |
| **Preselection** | Pick photos by criteria: who (any / all together / only them), date range, months, minimum sharpness, eyes open, smiles, landscape/portrait, skip near-identical shots, how many, spread over months or people. Templates: *Best 5 of each person*, *one per month*, *everyone together*. Download the originals as ZIP. |
| **Photo calendar** | Choose the year and the children. Clin Pic decides **who gets which month** and **which photo**: |

### How the calendar decides

1. **Birthday months** go to the birthday child.
2. Months you set by hand stay as you set them.
3. The remaining months are shared out **evenly** between the children. In *Smart* mode each month goes to
   the child whose photos fit that month best (a photo taken in that month, or in the same season),
   solved as an optimal assignment so no child ends up with a month they have no photos for.
   *Take turns* mode simply alternates.
4. For each month the best photo of that child is picked: taken in that month or season, child is the
   main subject, face large and sharp, smiling, eyes open, the right orientation, recent. A photo is never
   used twice, and different days/scenes are preferred.
5. Optional cover page with a photo of all the children together.

Every month shows alternatives — click one to swap it in (📌 pinned). Then **Print / save as PDF**
(A4, one page per month with a day grid and birthdays marked) or **Download photos (ZIP)** with files named
`01 January – Emma.jpg`, … ready to upload to any print service.

## Run it

```bash
npm install
npm run dev        # http://localhost:5173
npm run build      # static site in dist/ – host it anywhere
npm test           # unit tests for the selection / calendar logic
```

The build is a plain static site (relative paths), so `dist/` works on GitHub Pages, Netlify, a NAS or
any web server. A GitHub Pages workflow is included (`.github/workflows/deploy.yml`): enable
*Settings → Pages → Source: GitHub Actions* and every push to `main` publishes the app.

## Notes

* Supported formats: JPEG, PNG, WebP, AVIF. iPhone HEIC photos only work in Safari — export them as JPEG
  (or set the iPhone camera to "Most Compatible") for other browsers.
* The first analysis takes about 0.5–3 s per photo depending on the computer (uses the GPU via WebGL).
  Results are cached in the browser (IndexedDB), so adding the same folder again is instant and your
  names, birthdays and corrections are kept.
* Face recognition: [@vladmandic/face-api](https://github.com/vladmandic/face-api) (SSD MobileNet v1 detector,
  68-point landmarks for open/closed eyes, expression model for smiles, 128-d face embeddings).

## Project layout

```
src/lib/analyze.ts     image analysis in the browser (faces, sharpness, exposure, EXIF date)
src/lib/people.ts      grouping faces into people
src/lib/scoring.ts     photo scoring & diverse picking
src/lib/calendar.ts    calendar planner (who gets which month, which photo)
src/lib/store.ts       app state + IndexedDB persistence
src/components/        Library, People, Preselection, Calendar (+ print layout)
```
