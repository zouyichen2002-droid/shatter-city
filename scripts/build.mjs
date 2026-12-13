// Builds the download version of 碎城 into dist/:
//   shatter-city.html          one self-contained page: three.js is bundled in, nothing is fetched, so it plays offline
//   shatter-city-vX.Y.Z.zip    that page plus a short Chinese readme and the licences, for the GitHub release
// Browsers refuse ES modules over file://, so the game's module script is bundled into one classic inline script;
// that is what lets the page open by double-click from disk.
import { build } from 'esbuild';
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { deflateRawSync, crc32 } from 'node:zlib';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const pkg = JSON.parse(await readFile(path.join(root, 'package.json'), 'utf8'));
const src = await readFile(path.join(root, 'index.html'), 'utf8');

const take = (re, what) => {
  const m = src.match(re);
  if (!m) throw new Error(`index.html: ${what} not found`);
  return m;
};
const importMap = take(/<script type="importmap">[\s\S]*?<\/script>\s*/, 'import map');
const moduleScript = take(/<script type="module">([\s\S]*?)<\/script>/, 'module script');
const cdnWatchdog = take(/<script>\s*setTimeout\(function \(\) \{[\s\S]*?<\/script>\s*/, 'CDN timeout script');

const out = await build({
  stdin: { contents: moduleScript[1], resolveDir: root, sourcefile: 'game.js', loader: 'js' },
  bundle: true,
  format: 'iife',
  target: 'es2020',
  minify: true,
  charset: 'utf8',
  legalComments: 'eof',
  write: false,
  logLevel: 'warning'
});
// "</script" inside the code would end the inline script early
const js = out.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');

// replacer functions, so "$" sequences in the bundle are never read as replacement patterns
const html = src
  .replace(cdnWatchdog[0], () => '')
  .replace(importMap[0], () => '')
  .replace(moduleScript[0], () => `<script>\n${js}</script>`)
  .replace('<html lang="zh-CN">', () => `<html lang="zh-CN">\n<!-- 碎城 Shatter City v${pkg.version} 离线版 · ${pkg.homepage} · MIT -->`);

const dist = path.join(root, 'dist');
await mkdir(dist, { recursive: true });
await writeFile(path.join(dist, 'shatter-city.html'), html);

const readme = `碎城 Shatter City v${pkg.version} 离线版

怎么玩
  1. 把整个文件夹解压出来（不要在压缩包里直接打开）。
  2. 双击 shatter-city.html，用 Chrome、Edge 或 Firefox 打开。不需要联网。
  3. 点「拆除任务」或「自由破坏」开始，再点一下画面锁定鼠标。

操作
  鼠标          瞄准
  左键 / F      发射火箭
  右键          瞄准镜
  W A S D       移动，按住 Shift 跑
  空格          跳（脚下爆炸可以火箭跳）
  T             子弹时间
  R             重建城市（自由破坏模式）
  Esc           暂停
  手机/平板     左下角摇杆移动，拖动画面转视角，点一下发射

如果卡顿，在主菜单把画质调到「流畅」。需要支持 WebGL2 的浏览器，有独立显卡更流畅。
进度（任务星级、画质设置）保存在浏览器里。
Windows 用户也可以在发布页下载 ShatterCity.exe：桌面版，双击就能玩，F11 全屏。

源代码、更新和问题反馈：${pkg.homepage}
开源协议：MIT，见 LICENSE.txt
`;
const license = (await readFile(path.join(root, 'LICENSE'), 'utf8')) + `

---------------------------------------------------------------------------
shatter-city.html bundles three.js r170 (https://threejs.org):

The MIT License

Copyright © 2010-2024 three.js authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
`;
// Windows Notepad reads these as UTF-8 for sure with a BOM and CRLF line ends
const txt = s => Buffer.from('﻿' + s.replace(/\r?\n/g, '\r\n'), 'utf8');
const dir = 'shatter-city/';
const zip = makeZip([
  { name: dir + 'shatter-city.html', data: Buffer.from(html, 'utf8') },
  { name: dir + 'README.txt', data: txt(readme) },
  { name: dir + 'LICENSE.txt', data: txt(license) }
]);
const zipName = `shatter-city-v${pkg.version}.zip`;
await writeFile(path.join(dist, zipName), zip);
console.log(`dist/shatter-city.html  ${(Buffer.byteLength(html) / 1024).toFixed(0)} KB`);
console.log(`dist/${zipName}  ${(zip.length / 1024).toFixed(0)} KB`);

// minimal zip writer (deflate, UTF-8 names), enough for a handful of files
function makeZip(files) {
  const now = new Date();
  const time = (now.getHours() << 11) | (now.getMinutes() << 5) | (now.getSeconds() >> 1);
  const date = ((now.getFullYear() - 1980) << 9) | ((now.getMonth() + 1) << 5) | now.getDate();
  const parts = [], central = [];
  let offset = 0;
  for (const f of files) {
    const name = Buffer.from(f.name, 'utf8'), data = deflateRawSync(f.data, { level: 9 }), crc = crc32(f.data);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0); local.writeUInt16LE(20, 4); local.writeUInt16LE(0x0800, 6); local.writeUInt16LE(8, 8);
    local.writeUInt16LE(time, 10); local.writeUInt16LE(date, 12); local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(data.length, 18); local.writeUInt32LE(f.data.length, 22); local.writeUInt16LE(name.length, 26);
    parts.push(local, name, data);
    const entry = Buffer.alloc(46);
    entry.writeUInt32LE(0x02014b50, 0); entry.writeUInt16LE(20, 4); entry.writeUInt16LE(20, 6); entry.writeUInt16LE(0x0800, 8);
    entry.writeUInt16LE(8, 10); entry.writeUInt16LE(time, 12); entry.writeUInt16LE(date, 14); entry.writeUInt32LE(crc, 16);
    entry.writeUInt32LE(data.length, 20); entry.writeUInt32LE(f.data.length, 24); entry.writeUInt16LE(name.length, 28);
    entry.writeUInt32LE(offset, 42);
    central.push(entry, name);
    offset += local.length + name.length + data.length;
  }
  const dirBuf = Buffer.concat(central), end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(files.length, 8); end.writeUInt16LE(files.length, 10);
  end.writeUInt32LE(dirBuf.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...parts, dirBuf, end]);
}
