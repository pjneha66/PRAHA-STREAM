// Builds praha_flutter/assets/js/engines.js from the React app's TypeScript
// services, aliasing the Capacitor/native bridge to the sandbox shims.
//
//   node scripts/build-flutter-engines.mjs
import { build } from 'esbuild';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const shimDir = resolve(root, 'praha_flutter/tools/engines/shims');
const shims = {
  'androidBridge': 'androidBridge.ts',
  'tmdbConfig': 'tmdbConfig.ts',
  'crypto-js': 'crypto-js.ts',
  'cheerio': 'cheerio.ts',
  '@capacitor/core': 'capacitor-core.ts',
  'axios': 'axios.ts',
  'pluginTransport': 'pluginTransport.ts',
  'pluginRuntime': 'pluginRuntime.ts',
  'jszip': 'jszip.ts',
};

const shimPlugin = {
  name: 'praha-shims',
  setup(build) {
    build.onResolve({ filter: /.*/ }, (args) => {
      // Relative bridge/config modules keep their basename; package imports match whole.
      const key = args.path.startsWith('.')
        ? args.path.split('/').pop().replace(/\.ts$/, '')
        : args.path;
      const file = shims[key];
      if (file && (args.path.startsWith('.') || !args.path.includes('/'))) {
        return { path: resolve(shimDir, file) };
      }
      return null;
    });
  },
};

await build({
  entryPoints: [resolve(root, 'praha_flutter/tools/engines/entry.ts')],
  outfile: resolve(root, 'praha_flutter/assets/js/engines.js'),
  bundle: true,
  format: 'iife',
  target: 'es2019',
  minify: true,
  legalComments: 'none',
  define: { 'import.meta.env': '__PRAHA_ENV__' },
  plugins: [shimPlugin],
  logLevel: 'warning',
});
console.log('Built praha_flutter/assets/js/engines.js');
