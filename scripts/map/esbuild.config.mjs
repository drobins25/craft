// Maintainer build step. Run `npm run build` after a web-tree-sitter or grammar
// bump. Produces the two committed artifacts the user ships:
//   1. runner.js          - the single self-contained bundle (web-tree-sitter inlined)
//   2. grammars/*.wasm     - the runtime wasm + the curated grammar wasms (data assets)
// node_modules is build-time only and never committed.

import * as esbuild from 'esbuild';
import { copyFileSync, mkdirSync } from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

// DIR holds this config, package.json and the build-time node_modules (repo-root
// scripts/map/). The shipped map lives in the plugin: its src/ is the bundle
// entry, and runner.js + grammars/ are written back there.
const DIR = path.dirname(fileURLToPath(import.meta.url));
const PLUGIN_MAP = path.join(DIR, '..', '..', 'plugins', 'craft', 'scripts', 'map');
const GRAMMAR_DIR = path.join(PLUGIN_MAP, 'grammars');

// 1. Vendor the wasm data assets from build-time node_modules into grammars/.
mkdirSync(GRAMMAR_DIR, { recursive: true });
const WASM = [
  ['node_modules/web-tree-sitter/tree-sitter.wasm', 'tree-sitter.wasm'],
  ['node_modules/tree-sitter-wasms/out/tree-sitter-c_sharp.wasm', 'tree-sitter-c_sharp.wasm'],
  ['node_modules/tree-sitter-wasms/out/tree-sitter-typescript.wasm', 'tree-sitter-typescript.wasm'],
  ['node_modules/tree-sitter-wasms/out/tree-sitter-tsx.wasm', 'tree-sitter-tsx.wasm'],
  ['node_modules/tree-sitter-wasms/out/tree-sitter-java.wasm', 'tree-sitter-java.wasm'],
  ['node_modules/tree-sitter-wasms/out/tree-sitter-python.wasm', 'tree-sitter-python.wasm'],
  ['node_modules/tree-sitter-wasms/out/tree-sitter-javascript.wasm', 'tree-sitter-javascript.wasm'],
];
for (const [src, dest] of WASM) {
  copyFileSync(path.join(DIR, src), path.join(GRAMMAR_DIR, dest));
}

// 2. Bundle the runner to a single committed file. Node builtins stay external
//    (default for platform node); web-tree-sitter is inlined and loads its wasm
//    at runtime via the locateFile override in the source.
await esbuild.build({
  entryPoints: [path.join(PLUGIN_MAP, 'src/cli.js')],
  outfile: path.join(PLUGIN_MAP, 'runner.js'),
  // Module ids and source comments in the bundle are relative to the working
  // dir; pin it to the plugin map so the bundle reads the same as before.
  absWorkingDir: PLUGIN_MAP,
  // src/ sits outside this folder, so point bare imports at the build deps here.
  nodePaths: [path.join(DIR, 'node_modules')],
  bundle: true,
  platform: 'node',
  format: 'cjs',
  target: 'node18',
});

console.log('build complete: runner.js + grammars/*.wasm (' + WASM.length + ' wasm assets)');
