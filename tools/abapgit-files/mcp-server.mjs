#!/usr/bin/env node
// MCP server (stdio) around abapgit-files.mjs: write/read abapGit files in a local
// repo, cheap local consistency check, commit + push.
//
// Zero dependencies, plain Node.js (>= 18). Transport: newline-delimited JSON-RPC 2.0
// on stdin/stdout (MCP stdio transport). Nothing else may be written to stdout.
//
// Tool schemas and results are kept deliberately small: schemas are part of the
// agent's context on every call, results are read by the agent.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import readline from 'node:readline';
import {
  UserError, Repo, serializeObject, deserializeObject, tablToDdl, stripCdsComments, WRITTEN,
} from './abapgit-files.mjs';

const VERSION = '1.3.0';

// Shown to the agent once per session (MCP "instructions").
const INSTRUCTIONS = 'Off-stack ABAP in a local abapGit clone, no SAP access. Workflow: info (layout, packages) -> '
  + 'write_objects with all objects in one call (new packages in "packages", parent as info shows) and "commit": '
  + 'it checks references of the written objects and commits + pushes only if clean. Changes: no info needed - read_objects (all '
  + 'needed in one call) -> write_objects with "edits" (only the changed lines) and "commit". Errors name only the failed objects: resend just those. '
  + 'check/commit_push only for separate use. No need to list or read files yourself.';

// ---------------------------------------------------------------------------
// Tool definitions
// ---------------------------------------------------------------------------

const S = { type: 'string' };
const REPO = { type: 'string', description: 'Local repo root (has .abapgit.xml); Windows, POSIX or Git Bash path' };

const TOOLS = [
  {
    name: 'info',
    description: 'Repo layout: packages (folder, parent, language version, object count), descriptor packages not yet in the repo. Call first instead of listing files.',
    inputSchema: { type: 'object', properties: { repo: REPO }, required: ['repo'] },
  },
  {
    name: 'write_objects',
    description: 'Create/update ABAP objects as abapGit files. Complete format, no need to read examples. '
      + 'All: type,name,package (default: see "package"),description (default for sources: @EndUserText.label); source for DDLS,DCLS,BDEF,SRVD,DDLX,CLAS,INTF,PROG,FUGR. '
      + 'CLAS +testclasses,localsImp,localsDef. '
      + 'TABL: source = table DDL as in ADT (@EndUserText.label, @AbapCatalog.enhancement.category/deliveryClass/dataMaintenance, '
      + 'define table x { key client : abap.clnt not null; f : abap.char(10); ... }) - or fields[{name,key?,notNull?,type,reference}]. '
      + 'SRVB serviceDefinition, optional bindingType (odataV4Ui default|odataV4WebApi|odataV2Ui|odataV2WebApi),serviceVersion (1 default),published (true default). '
      + 'DTEL domain|dataType+length,labels; DOMA dataType,length,values; MSAG messages. '
      + 'delete:true; edits[{old,new,key?}] instead of source for small changes (old exactly once). '
      + 'Omitted keys keep existing values (defaults for new objects). Language version comes from the package: omit it.',
    inputSchema: {
      type: 'object',
      properties: {
        repo: REPO,
        objects: { type: 'array', items: { type: 'object' } },
        packages: { type: 'array', items: { type: 'object' }, description: 'New packages first: [{name,description,parent}]' },
        package: { type: 'string', description: 'Default package for new objects without "package" (else: the only new package of this call)' },
        commit: { type: 'string', description: 'Commit message: commit + push the written folders if no error/problem' },
      },
      required: ['repo', 'objects'],
    },
  },
  {
    name: 'read_objects',
    description: 'Read objects as the JSON write_objects accepts (tables as DDL source); change them with edits.',
    inputSchema: {
      type: 'object',
      properties: { repo: REPO, objects: { type: 'array', items: S, description: '"TYPE:NAME" or "NAME"' } },
      required: ['repo', 'objects'],
    },
  },
  {
    name: 'check',
    description: 'Local check without SAP: object names referenced in CDS, BDEF, SRVD, DDLX, DCLS, SRVB and behavior pools exist in the repo or a sibling clone (non-Z/Y = SAP); source names match file names; XML parses.',
    inputSchema: { type: 'object', properties: { repo: REPO, package: { type: 'string', description: 'Limit to package incl. subpackages' } }, required: ['repo'] },
  },
  {
    name: 'commit_push',
    description: 'git add (paths, default src/ and installer/), commit, push current branch. Never forces.',
    inputSchema: {
      type: 'object',
      properties: { repo: REPO, message: S, paths: { type: 'array', items: S } },
      required: ['repo', 'message'],
    },
  },
];

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const need = (args, key, kind) => {
  const v = args?.[key];
  const ok = kind === 'array' ? Array.isArray(v) : typeof v === kind && v !== '';
  if (!ok) throw new UserError(`"${key}" (${kind}) is required`);
  return v;
};
// Folder logic FULL: the root package name is not stored in the repo. The CLI infers
// it from the first-level folder names (or --root-package); here it is taken from the
// installation descriptor where that is unambiguous, so that new first-level packages
// can name their real parent:
//   1. the parent of the descriptor packages that are first-level folders, else
//   2. the only descriptor parent that is neither a descriptor package nor a folder.
// Otherwise the CLI inference is used; if that collides with a first-level folder
// (repo with a single package folder), the root is "$ROOT".
// 0. First choice: abapGit maps the starting folder to the repository package, which
//    the descriptor names in repositories[].package (entry whose url is this clone's
//    origin, else the only entry).
function descriptorRepoPackage(root) {
  const f = path.join(root, 'installer', 'installation-descriptor.json');
  if (!fs.existsSync(f)) return null;
  let repos;
  try { repos = JSON.parse(fs.readFileSync(f, 'utf8').replace(/^﻿/, '')).repositories; } catch { return null; }
  if (!Array.isArray(repos) || !repos.length) return null;
  const norm = (u) => String(u || '').toLowerCase().replace(/\.git$/, '').replace(/\/+$/, '');
  const origin = norm(spawnSync('git', ['remote', 'get-url', 'origin'], { cwd: root, encoding: 'utf8' }).stdout?.trim());
  const hit = repos.find((r) => origin && norm(r?.url) === origin) || (repos.length === 1 ? repos[0] : null);
  return hit?.package ? String(hit.package).toUpperCase() : null;
}

// Repo path as the caller wrote it: Windows, POSIX, or Git Bash/MSYS (/c/..., /tmp/...).
// Walks up to the folder with .abapgit.xml, so a subfolder of the repo works too.
function repoRoot(args, { gitRoot = false } = {}) {
  const raw = need(args, 'repo', 'string').trim();
  const cands = [raw];
  if (process.platform === 'win32' && raw.startsWith('/')) {
    const m = raw.match(/^\/([a-zA-Z])(\/.*)?$/);
    if (m) cands.push(`${m[1]}:${m[2] || '/'}`);
    if (/^\/tmp(\/|$)/.test(raw)) cands.push(path.join(os.tmpdir(), raw.slice(4)));
    const cp = spawnSync('cygpath', ['-w', raw], { encoding: 'utf8' });
    if (cp.status === 0 && cp.stdout.trim()) cands.push(cp.stdout.trim());
  }
  const marker = gitRoot ? '.git' : '.abapgit.xml';
  for (const c of cands) {
    let d = path.resolve(c);
    if (!fs.existsSync(d)) continue;
    for (;;) {
      if (fs.existsSync(path.join(d, marker))) return d;
      const up = path.dirname(d);
      if (up === d) break;
      d = up;
    }
  }
  throw new UserError(`no ${marker} in ${raw} or above${cands.length > 1 ? ` (also tried ${cands.slice(1).join(', ')})` : ''}`);
}
function openRepo(root) {
  const probe = new Repo(root, { rootPackage: '$ROOT' });
  if (probe.folderLogic !== 'FULL') return new Repo(root);
  const repoPkg = descriptorRepoPackage(probe.root);
  if (repoPkg) return new Repo(root, { rootPackage: repoPkg });
  const desc = probe.descriptorPackages;
  const first = [...probe.pkgDirs].filter(([, d]) => path.dirname(d) === probe.srcRoot).map(([p]) => p);
  let c = new Set(first.map((p) => desc.get(p)?.parent).filter(Boolean));
  if (c.size !== 1) c = new Set([...desc.values()].map((d) => d.parent).filter((p) => p && !desc.has(p) && !probe.pkgDirs.has(p)));
  if (c.size === 1) return new Repo(root, { rootPackage: [...c][0] });
  try { return new Repo(root); } catch (e) { if (e instanceof UserError && /exists in two folders/.test(e.message)) return probe; throw e; }
}
const rel = (repo, f) => path.relative(repo.root, f).replace(/\\/g, '/');

// Short file list: common folder once, then the file names.
function fileList(repo, files) {
  if (!files.length) return '';
  const r = files.map((f) => rel(repo, f));
  const dirs = new Set(r.map((f) => path.posix.dirname(f)));
  if (dirs.size === 1) return `${[...dirs][0]}/{${r.map((f) => path.posix.basename(f)).join(',')}}`;
  return r.join(', ');
}

// Edit distance, for "did you mean" on unknown keys.
function dist(a, b) {
  const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)]);
  for (let j = 1; j <= b.length; j++) d[0][j] = j;
  for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++) {
    d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
  }
  return d[a.length][b.length];
}
// The serializer lists all supported keys; a close match is shorter and clearer.
function shortenError(msg) {
  const m = /^(.*unknown key "([^"]+)") \(supported: ([^)]*)\)$/.exec(msg);
  if (!m) return msg;
  const best = m[3].split(', ').map((k) => [k, dist(k.toLowerCase(), m[2].toLowerCase())]).sort((a, b) => a[1] - b[1])[0];
  return best && best[1] <= 2 ? `${m[1]} - did you mean "${best[0]}"?` : msg;
}

// Warnings that are expected for every new object and only cost tokens.
const QUIET = [/^no \.baseinfo written/];

// ---------------------------------------------------------------------------
// write_objects
// ---------------------------------------------------------------------------

// Fill what a new object can derive: package (default package of the call) and description
// (@EndUserText.label of its source). Existing objects keep their values anyway.
function withDefaults(repo, o, defaultPkg) {
  if (!o || typeof o !== 'object' || o.delete || o.type === undefined || o.name === undefined) return o;
  const type = String(o.type).toUpperCase();
  if (type === 'DEVC' || repo.get(type, String(o.name).toUpperCase())) return o;
  const add = {};
  if (o.package === undefined && defaultPkg) add.package = defaultPkg;
  if (o.description === undefined && typeof o.source === 'string') {
    const m = o.source.match(/@EndUserText\.label\s*:\s*'((?:[^'\\]|'')*)'/);
    if (m) add.description = m[1].replace(/''/g, "'");
  }
  return Object.keys(add).length ? { ...o, ...add } : o;
}

function writeObjects(args) {
  const repo = openRepo(repoRoot(args));
  const objects = need(args, 'objects', 'array');
  const pkgs = (args.packages || []).map((p) => (typeof p === 'string' ? { name: p } : p)).map((p) => {
    const o = { type: 'DEVC', name: p.name };
    if (p.description !== undefined) o.description = p.description;
    if (p.parent !== undefined) o.package = p.parent;
    return o;
  });
  // packages first (sorted by folder depth of the parent is not needed: a parent
  // must exist before its child, so keep the given order for DEVC objects)
  const all = [...pkgs, ...objects];
  const list = [...all.filter((o) => String(o?.type).toUpperCase() === 'DEVC'), ...all.filter((o) => String(o?.type).toUpperCase() !== 'DEVC')];
  // Package for new objects without one: "package" argument, else the only new package.
  const defaultPkg = args.package ? String(args.package).toUpperCase() : (pkgs.length === 1 ? String(pkgs[0].name).toUpperCase() : undefined);
  const lines = [];
  let errors = 0; const count = {}; const touched = [];
  for (let o of list) {
    const id = `${String(o?.type ?? '?').toUpperCase()}:${String(o?.name ?? '?').toUpperCase()}`;
    try {
      if (o?.edits !== undefined) o = applyEdits(repo, o, id);
      o = withDefaults(repo, o, defaultPkg);
      const r = serializeObject(repo, o, {});
      repo.scan();
      if (r.action !== 'deleted') touched.push(id);
      count[r.action] = (count[r.action] || 0) + 1;
      let line = `${r.action} ${r.object}`;
      if (r.written.length) line += ` ${fileList(repo, r.written)}`;
      if (r.deleted.length) line += ` deleted ${fileList(repo, r.deleted)}`;
      const warn = r.warnings.filter((w) => !QUIET.some((q) => q.test(w)));
      if (warn.length) line += ` WARN: ${warn.join('; ')}`;
      lines.push(line);
    } catch (e) {
      if (!(e instanceof UserError)) throw e;
      errors++;
      lines.push(`ERROR ${id}: ${shortenError(e.message).replace(new RegExp(`^${id.replace(':', ' ').replace(/[$/]/g, '\\$&')}: `, 'i'), '')}`);
    } finally { WRITTEN.clear(); }
  }
  const summary = Object.entries(count).map(([k, n]) => `${n} ${k}`).join(', ');
  const head = errors ? `ERRORS: ${errors} of ${list.length} failed (others written${summary ? `: ${summary}` : ''}); fix and resend only the failed ones`
    : `OK: ${summary || 'nothing to do'}`;
  // Reference check of the written objects (local, milliseconds): saves a separate check call.
  const scope = touched.map((k) => repo.objects.get(k)).filter(Boolean);
  const { problems } = checkObjects(repo, scope);
  const tail = [problems.length ? `CHECK: ${problems.length} problem(s)` : `check: OK (${scope.length} written objects)`, ...problems];
  // Optional commit + push in the same call, only when everything is clean.
  if (args.commit !== undefined) {
    if (errors || problems.length) tail.push('not committed: fix the errors/problems first');
    else {
      const dirs = [...new Set(scope.map((o) => o.dir))].map((d) => rel(repo, d));
      const c = commitPush({ repo: repo.root, message: String(args.commit), paths: dirs.length ? dirs : undefined });
      tail.push(c.text);
      if (c.isError) return { text: [head, ...lines, ...tail].join('\n'), isError: true };
    }
  }
  return { text: [head, ...lines, ...tail].join('\n'), isError: errors > 0 || problems.length > 0 };
}

// "edits": [{old, new}] on the source of an existing object instead of the whole source
// (fewer output tokens for small changes). Each "old" must occur exactly once; the edits
// apply in order. "key" selects another source part (CLAS: testclasses, localsImp, ...).
// Agent view of an object: tables as DDL source (like CDS), everything else as deserialize gives it.
const view = (j) => (j?.type === 'TABL' ? tablToDdl(j) : j);

function applyEdits(repo, o, id) {
  if (!Array.isArray(o.edits) || !o.edits.length) throw new UserError('"edits" must be a non-empty array of {old, new}');
  const existing = repo.get(String(o.type).toUpperCase(), String(o.name).toUpperCase());
  if (!existing) throw new UserError('edits need an existing object - send "source" for a new one');
  const cur = view(deserializeObject(repo, existing));
  const out = { ...o }; delete out.edits;
  for (const [i, e] of o.edits.entries()) {
    const key = e?.key || 'source';
    if (typeof e?.old !== 'string' || typeof e?.new !== 'string') throw new UserError(`edits[${i}]: "old" and "new" (strings) are required`);
    let text = out[key] ?? cur[key];
    if (typeof text !== 'string') throw new UserError(`edits[${i}]: ${id} has no source part "${key}"`);
    const norm = (s) => s.replace(/\r\n/g, '\n');
    text = norm(text); const oldS = norm(e.old);
    const n = oldS ? text.split(oldS).length - 1 : 0;
    if (n !== 1) throw new UserError(`edits[${i}]: "old" found ${n} times in ${key} (must be exactly once; include more context)`);
    out[key] = text.replace(oldS, () => norm(e.new));
  }
  return out;
}

// ---------------------------------------------------------------------------
// info
// ---------------------------------------------------------------------------

function info(args) {
  const repo = openRepo(repoRoot(args));
  const count = new Map();
  for (const o of repo.objects.values()) if (o.type !== 'DEVC') count.set(o.dir, (count.get(o.dir) || 0) + 1);
  const lv = (p) => repo.descriptorPackages.get(p)?.languageVersion;
  const lines = [`folder logic ${repo.folderLogic}; ${rel(repo, repo.srcRoot)}/ = package ${repo.rootPackage}${repo.rootPackageInferred ? ' (inferred)' : ''}`];
  for (const [p, d] of [...repo.pkgDirs].sort((a, b) => a[1].localeCompare(b[1]))) {
    const parent = repo.parentPackage(p);
    lines.push(`${p}: ${rel(repo, d) || '.'}/, parent ${parent || '-'}${lv(p) ? `, ${lv(p)}` : ''}, ${count.get(d) || 0} object(s)`);
  }
  const missing = [...repo.descriptorPackages].filter(([p]) => !repo.pkgDirs.has(p) && p !== repo.rootPackage);
  if (missing.length) {
    lines.push('descriptor packages not in the repo (create with write_objects packages:[{name,parent,description}]):');
    for (const [p, d] of missing) lines.push(`  ${p}: parent ${d.parent || '-'}${d.languageVersion ? `, ${d.languageVersion}` : ''}`);
  }
  return { text: lines.join('\n') };
}

// ---------------------------------------------------------------------------
// read_objects
// ---------------------------------------------------------------------------

function readObjects(args) {
  const repo = openRepo(repoRoot(args));
  const specs = need(args, 'objects', 'array');
  const out = []; const missing = [];
  for (const spec of specs) {
    const s = String(spec);
    const [t, n] = s.includes(':') ? s.split(':') : [null, s];
    const name = n.toUpperCase();
    const hits = t ? [repo.get(t.toUpperCase(), name)].filter(Boolean) : [...repo.objects.values()].filter((o) => o.name === name);
    if (!hits.length) missing.push(s);
    for (const o of hits) out.push(view(deserializeObject(repo, o)));
  }
  const text = JSON.stringify({ objects: out });
  if (missing.length) return { text: `NOT FOUND: ${missing.join(', ')}\n${text}`, isError: !out.length };
  return { text };
}

// ---------------------------------------------------------------------------
// check
// ---------------------------------------------------------------------------

const ID = '([\\w/]+)';
// [regex, label]; group 1 = referenced name
const REFS = {
  DDLS: [
    [new RegExp(`\\bselect\\s+(?:distinct\\s+)?from\\s+${ID}`, 'gi'), 'select from'],
    [new RegExp(`\\bprojection\\s+on\\s+${ID}`, 'gi'), 'projection on'],
    [new RegExp(`\\bjoin\\s+${ID}`, 'gi'), 'join'],
    [new RegExp(`\\bcomposition\\s*(?:\\[[^\\]]*\\]\\s*)?of\\s+${ID}`, 'gi'), 'composition of'],
    [new RegExp(`\\bassociation\\s*(?:\\[[^\\]]*\\]\\s*)?to\\s+(?:parent\\s+)?${ID}`, 'gi'), 'association to'],
    [new RegExp(`\\bredirected\\s+to\\s+(?:composition\\s+child\\s+|parent\\s+)?${ID}`, 'gi'), 'redirected to'],
  ],
  BDEF: [
    [new RegExp(`\\bdefine\\s+behavior\\s+for\\s+${ID}`, 'gi'), 'define behavior for'],
    [new RegExp(`\\bpersistent\\s+table\\s+${ID}`, 'gi'), 'persistent table'],
    [new RegExp(`\\bdraft\\s+table\\s+${ID}`, 'gi'), 'draft table'],
    [new RegExp(`\\bimplementation\\s+in\\s+class\\s+${ID}`, 'gi'), 'implementation in class'],
  ],
  SRVD: [[new RegExp(`\\bexpose\\s+${ID}`, 'gi'), 'expose']],
  DDLX: [[new RegExp(`\\bannotate\\s+(?:view|entity)\\s+${ID}`, 'gi'), 'annotate']],
  DCLS: [[new RegExp(`\\bgrant\\s+select\\s+on\\s+${ID}`, 'gi'), 'grant select on']],
  CLAS: [[new RegExp(`\\bfor\\s+behavior\\s+of\\s+${ID}`, 'gi'), 'for behavior of']],
};
// name declared in the source must equal the object name; group 1 = declared name
const DECL = {
  DDLS: /\bdefine\s+(?:root\s+)?(?:transient\s+)?(?:view\s+entity|view|table\s+function|abstract\s+entity|custom\s+entity|hierarchy)\s+([\w/]+)/i,
  CLAS: /\bclass\s+([\w/]+)\s+definition\b[^.]*\bpublic\b/i,
  INTF: /\binterface\s+([\w/]+)\s+public\b/i,
  SRVD: /\bdefine\s+service\s+([\w/]+)/i,
  BDEF: /\bdefine\s+behavior\s+for\s+([\w/]+)/i,
};
const SOURCE_SUFFIX = { DDLS: 'asddls', BDEF: 'asbdef', SRVD: 'srvdsrv', DDLX: 'asddlxs', DCLS: 'asdcls', CLAS: 'abap', INTF: 'abap' };

const stripAbap = (s) => s.split(/\r?\n/).filter((l) => !/^\*/.test(l)).map((l) => l.replace(/"[^'`|]*$/, '')).join('\n');
const stripStrings = (s) => s.replace(/'(?:[^'\n]|'')*'/g, "''");
const isCustomer = (n) => /^[ZY]/i.test(n);

// Object names of the other abapGit clones in the parent folder: [[folder, Set], ...].
function siblingNames(root) {
  const parent = path.dirname(root);
  const out = [];
  for (const e of fs.readdirSync(parent, { withFileTypes: true })) {
    const dir = path.join(parent, e.name);
    if (!e.isDirectory() || dir === root || !fs.existsSync(path.join(dir, '.abapgit.xml'))) continue;
    try { out.push([e.name, new Set([...new Repo(dir, { rootPackage: '$ROOT' }).objects.values()].map((o) => o.name))]); } catch { /* not readable: skip */ }
  }
  return out;
}

function check(args) {
  const repo = openRepo(repoRoot(args));
  let scope = [...repo.objects.values()];
  if (args.package) {
    const dir = repo.pkgDirs.get(String(args.package).toUpperCase());
    if (!dir) throw new UserError(`package ${args.package} not found in repo`);
    scope = scope.filter((o) => o.dir === dir || o.dir.startsWith(dir + path.sep));
  }
  const { problems, found } = checkObjects(repo, scope);
  const lines = [problems.length ? `PROBLEMS: ${problems.length} (${scope.length} objects checked)` : `OK: ${scope.length} objects checked`, ...problems];
  if (found.size) lines.push(`info: ${[...found].map(([r, n]) => `${n} reference(s) found in ../${r}`).join(', ')} (must be installed first)`);
  const lint = runAbaplint(repo, args.package ? repo.pkgDirs.get(String(args.package).toUpperCase()) : null);
  if (lint) lines.push(lint);
  return { text: lines.join('\n') };
}

// Reference and name check of the given objects; problems as lines, found = names that
// exist only in a sibling clone (dependency), per clone.
function checkObjects(repo, scope) {
  const names = new Set([...repo.objects.values()].map((o) => o.name));
  const problems = []; const missing = [];
  for (const o of scope) {
    const id = `${o.type}:${o.name}`;
    try { repo.values(o); } catch (e) { problems.push(`${id}: XML: ${e.message}`); continue; }
    const suffix = SOURCE_SUFFIX[o.type];
    const f = suffix && o.files.get(suffix);
    if (f) {
      if (o.type === 'BDEF' && /^\s*extension\b/i.test(stripCdsComments(fs.readFileSync(f, 'utf8')))) continue;
      const raw = fs.readFileSync(f, 'utf8');
      const src = stripStrings(o.type === 'CLAS' || o.type === 'INTF' ? stripAbap(raw) : stripCdsComments(raw));
      const decl = DECL[o.type]?.exec(src);
      if (decl && decl[1].toUpperCase() !== o.name && !(o.type === 'DDLS' && /\bextend\b/i.test(src.slice(0, decl.index)))) {
        problems.push(`${id}: source declares ${decl[1]}, file name says ${o.name} - rename one`);
      }
      const seen = new Set();
      for (const [re, label] of REFS[o.type] || []) {
        re.lastIndex = 0;
        for (let m; (m = re.exec(src));) {
          const n = m[1].toUpperCase();
          if (seen.has(n) || !isCustomer(n) || names.has(n)) continue;
          seen.add(n);
          missing.push({ id, label, name: m[1] });
        }
      }
    }
    if (o.type === 'SRVB') {
      const sd = deserializeObject(repo, o).serviceDefinition;
      if (sd && isCustomer(sd) && !repo.get('SRVD', sd.toUpperCase())) missing.push({ id, label: 'service definition', name: sd });
    }
  }
  // Names missing here may live in another local abapGit clone next to the repo
  // (dependency such as the core repo of an add-on): reported as info, not as problem.
  const found = new Map(); // sibling repo -> count
  if (missing.length) {
    const sib = siblingNames(repo.root);
    for (const x of missing) {
      const hit = sib.find(([, set]) => set.has(x.name.toUpperCase()));
      if (hit) found.set(hit[0], (found.get(hit[0]) || 0) + 1);
      else problems.push(`${x.id}: ${x.label} ${x.name} - not in repo`);
    }
  }
  return { problems, found };
}

// abaplint CLI, only if installed (skipped silently otherwise). Run through the shell
// (npm installs a .cmd shim on Windows); the command line contains only temp paths.
const sh = (cmd, cwd, timeout) => spawnSync(cmd, { shell: true, cwd, timeout, encoding: 'utf8' });
let abaplintCmd;
function findAbaplint() {
  if (abaplintCmd !== undefined) return abaplintCmd;
  const r = sh('abaplint --version', process.cwd(), 15000);
  abaplintCmd = r.status === 0 ? 'abaplint' : null;
  return abaplintCmd;
}
function runAbaplint(repo, dir) {
  if (!findAbaplint()) return null;
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'abaplint-'));
  try {
    let cfgFile = ['abaplint.json', 'abaplint.jsonc'].map((n) => path.join(repo.root, n)).find((f) => fs.existsSync(f));
    if (!cfgFile || dir) {
      const d = sh('abaplint -d', repo.root, 30000);
      const cfg = JSON.parse(cfgFile ? fs.readFileSync(cfgFile, 'utf8') : d.stdout);
      const relDir = path.relative(repo.root, dir || repo.srcRoot).replace(/\\/g, '/');
      cfg.global = { ...(cfg.global || {}), files: `/${relDir}/**/*.*` };
      cfgFile = path.join(tmp, 'abaplint.json');
      fs.writeFileSync(cfgFile, JSON.stringify(cfg));
    }
    const out = path.join(tmp, 'out.json');
    sh(`abaplint "${cfgFile}" -f json --outfile "${out}"`, repo.root, 120000);
    if (!fs.existsSync(out)) return 'abaplint: no result';
    const issues = JSON.parse(fs.readFileSync(out, 'utf8'));
    if (!issues.length) return 'abaplint: OK';
    const max = 30;
    return [`abaplint: ${issues.length} issue(s)${issues.length > max ? `, first ${max}` : ''}`,
      ...issues.slice(0, max).map((i) => `${path.basename(i.file)}:${i.start?.row}: ${i.key}: ${i.description}`)].join('\n');
  } catch (e) {
    return `abaplint: failed (${e.message})`;
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

// ---------------------------------------------------------------------------
// commit_push
// ---------------------------------------------------------------------------

function git(cwd, args, input) {
  const r = spawnSync('git', args, { cwd, input, encoding: 'utf8', timeout: 120000 });
  return { ok: r.status === 0, out: `${r.stdout || ''}${r.stderr || ''}`.trim() };
}

function commitPush(args) {
  const root = repoRoot(args, { gitRoot: true });
  const message = need(args, 'message', 'string');
  if (!fs.existsSync(path.join(root, '.git'))) throw new UserError(`${root} is not a git repo root`);
  let paths = args.paths;
  if (!paths?.length) {
    const repo = openRepo(root);
    paths = [path.relative(root, repo.srcRoot) || '.', 'installer'].filter((p) => fs.existsSync(path.join(root, p)));
  }
  const add = git(root, ['add', '--', ...paths]);
  if (!add.ok) return { text: `ERROR git add: ${add.out}`, isError: true };
  if (git(root, ['diff', '--cached', '--quiet']).ok) return { text: 'ERROR nothing staged to commit (no changes in the given paths)', isError: true };
  const c = git(root, ['commit', '-q', '-F', '-'], message.endsWith('\n') ? message : `${message}\n`);
  if (!c.ok) return { text: `ERROR git commit: ${c.out}`, isError: true };
  const hash = git(root, ['rev-parse', '--short', 'HEAD']).out;
  const branch = git(root, ['rev-parse', '--abbrev-ref', 'HEAD']).out;
  const upstream = git(root, ['rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}']).ok;
  const p = upstream ? git(root, ['push', '-q']) : git(root, ['push', '-q', 'origin', 'HEAD']);
  if (!p.ok) return { text: `COMMITTED ${hash} on ${branch}, PUSH FAILED (commit is local): ${p.out}`, isError: true };
  return { text: `OK ${hash} pushed to ${branch}` };
}

// ---------------------------------------------------------------------------
// JSON-RPC / MCP stdio
// ---------------------------------------------------------------------------

const HANDLERS = { info, write_objects: writeObjects, read_objects: readObjects, check, commit_push: commitPush };

function send(msg) { process.stdout.write(JSON.stringify(msg) + '\n'); }

function handle(msg) {
  const { id, method, params } = msg;
  const reply = (result) => { if (id !== undefined) send({ jsonrpc: '2.0', id, result }); };
  const error = (code, message) => { if (id !== undefined) send({ jsonrpc: '2.0', id, error: { code, message } }); };
  switch (method) {
    case 'initialize':
      return reply({
        protocolVersion: typeof params?.protocolVersion === 'string' ? params.protocolVersion : '2025-06-18',
        capabilities: { tools: {} },
        serverInfo: { name: 'abapgit-files', version: VERSION },
        instructions: INSTRUCTIONS,
      });
    case 'ping': return reply({});
    case 'tools/list': return reply({ tools: TOOLS });
    case 'tools/call': {
      const fn = HANDLERS[params?.name];
      if (!fn) return error(-32602, `unknown tool ${params?.name}`);
      try {
        const r = fn(params.arguments || {});
        return reply({ content: [{ type: 'text', text: r.text }], isError: !!r.isError });
      } catch (e) {
        const text = e instanceof UserError ? `ERROR: ${e.message}` : `INTERNAL ERROR: ${e.stack || e}`;
        return reply({ content: [{ type: 'text', text }], isError: true });
      }
    }
    default:
      if (method?.startsWith('notifications/')) return undefined;
      return error(-32601, `method not found: ${method}`);
  }
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on('line', (line) => {
  if (!line.trim()) return;
  let msg;
  try { msg = JSON.parse(line); } catch { send({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'parse error' } }); return; }
  for (const m of Array.isArray(msg) ? msg : [msg]) {
    try { handle(m); } catch (e) { if (m?.id !== undefined) send({ jsonrpc: '2.0', id: m.id, error: { code: -32603, message: String(e?.message || e) } }); }
  }
});
rl.on('close', () => process.exit(0));
