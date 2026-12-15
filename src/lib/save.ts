/**
 * Save a generated file. Inside the Claude artifact viewer, downloads go
 * through its `downloads` capability (the viewer confirms the file); on any
 * normal web host a regular browser download is used.
 */
type Downloads = { save(r: { filename: string; data: Blob }): Promise<unknown> };
type ClaudeHost = { use(name: string): Promise<unknown> };

export const inClaude = (): boolean => typeof (window as unknown as { claude?: ClaudeHost }).claude?.use === 'function';

export async function saveFile(data: Blob, filename: string): Promise<void> {
  if (inClaude()) {
    const d = (await (window as unknown as { claude: ClaudeHost }).claude.use('downloads')) as Downloads | null;
    if (!d) throw new Error('Saving files is not available in this view. Open the app in a browser on a computer.');
    try {
      await d.save({ filename, data });
    } catch (e) {
      const code = (e as { code?: string }).code;
      if (code === 'declined') return;
      if (code === 'host_unavailable') throw new Error('This app cannot save files here. Open it in a browser on a computer.');
      throw new Error((e as { message?: string }).message || 'Could not save the file.');
    }
    return;
  }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(data);
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 60_000);
}
