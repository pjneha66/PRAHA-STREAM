// JSZip from the sandbox's own ZIP library (assets/js/jszip.js). A payload that
// crossed TextEncoder comes as UTF-8 bytes of a latin-1 string, so a failed
// read is retried with the decoded string, which carries the original bytes.
const g: any = globalThis;

function readBytes(data: any): Uint8Array | null {
  if (data instanceof ArrayBuffer) return new Uint8Array(data);
  if (ArrayBuffer.isView(data)) return new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
  return null;
}

const JSZipShim = {
  async loadAsync(data: any) {
    const lib = g.JSZip;
    if (!lib) throw new Error('The ZIP library is not loaded.');
    try {
      return await lib.loadAsync(data);
    } catch (first) {
      const bytes = readBytes(data);
      if (!bytes || typeof g.__utf8Decode !== 'function') throw first;
      try {
        return await lib.loadAsync(g.__utf8Decode(bytes));
      } catch (_) {
        throw first;
      }
    }
  },
};

export default JSZipShim;
