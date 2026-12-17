// Run with the Web workspace's tsx. Pass a Web checkout to refresh the snapshot.
import { writeFileSync, copyFileSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const web = resolve(process.argv[2] || '../web');
const load = (path) => import(pathToFileURL(resolve(web, path)).href);
const { openBuiltinCatalog } = await load('server/galleryCatalog.ts');
const { DEFAULT_CREATIVE_SETTINGS } = await load('shared/galleryDefaults.ts');
const catalog = openBuiltinCatalog();
if (catalog.status !== 'ready') throw Error('No matching Web catalog');
const rows = Array.from(catalog.entries.values(), ({original, material, ...group}) => ({
  ...group, ...material, size: original.byte_size, hash: original.sha256,
}));
writeFileSync('assets/gallery/catalog.json.gz', gzipSync(JSON.stringify(rows), {level: 9}));
writeFileSync('assets/gallery/defaults.json', JSON.stringify(DEFAULT_CREATIVE_SETTINGS, null, 2) + '\n');
copyFileSync(resolve(web, 'public/third-party-notices.txt'), 'assets/gallery/notices.txt');
console.log(`${rows.length} variants, ${new Set(rows.map(row => row.groupId)).size} groups`);
