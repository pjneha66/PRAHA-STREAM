// Bundled engines use the vendor cheerio already loaded into the sandbox.
const cheerio = (globalThis as any).cheerio;
export const load = (input: unknown, options?: unknown) => cheerio.load(input, options);
export const decodeStream = (input: unknown, options?: unknown) => cheerio.load(input, options);
export default cheerio;
