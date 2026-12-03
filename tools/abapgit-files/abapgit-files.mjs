#!/usr/bin/env node
// abapgit-files: convert a small JSON description of ABAP objects into
// abapGit-format files in a local git checkout, and back.
//
// Zero dependencies, plain Node.js (>= 18), ES module.
//
//   node abapgit-files.mjs serialize   <input.json|-> --repo <repo root> [--dry-run]
//   node abapgit-files.mjs deserialize <repo root> --objects CLAS:ZCL_X,DDLS:ZI_X [--full]
//   node abapgit-files.mjs selftest    <repo root> [--types CLAS,DDLS] [--keep]
//
// See README.md for the JSON shape.

import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

class UserError extends Error {}
const fail = (msg) => { throw new UserError(msg); };
const isObj = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const clone = (v) => (v === undefined ? undefined : JSON.parse(JSON.stringify(v)));
const deepEqual = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const BOM = '﻿';

function readText(file) {
  const buf = fs.readFileSync(file);
  const text = buf.toString('utf8');
  // Binary or invalid UTF-8 content cannot be represented as a JSON string.
  if (!Buffer.from(text, 'utf8').equals(buf)) return { base64: buf.toString('base64') };
  return text;
}
// Local checkouts may have CRLF working-tree files (core.autocrlf) while abapGit
// writes LF. A file is "pure CRLF" if every LF is preceded by CR.
const isPureCrlf = (t) => typeof t === 'string' && t.includes('\r\n') && t.split('\r\n').length === t.split('\n').length;
const toLf = (t) => (isPureCrlf(t) ? t.replace(/\r\n/g, '\n') : t);
function contentToBuffer(content) {
  if (isObj(content) && typeof content.base64 === 'string') return Buffer.from(content.base64, 'base64');
  if (typeof content !== 'string') fail('file content must be a string or {"base64": "..."}');
  return Buffer.from(content, 'utf8');
}

// ---------------------------------------------------------------------------
// abapGit XML: parse / write (exact round trip for abapGit-written files)
// ---------------------------------------------------------------------------

const ENT = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
const decodeXml = (s) => s.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-z]+);/g, (m, e) => {
  if (e[0] === '#') return String.fromCodePoint(e[1] === 'x' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10));
  return ENT[e] ?? m;
});
const encodeXml = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
  .replace(/"/g, '&quot;').replace(/'/g, '&apos;');

function parseXml(text) {
  let start = text.indexOf('<abapGit');
  if (start < 0) start = text.indexOf('<asx:abap');
  if (start < 0) fail('not an abapGit XML file');
  const prolog = text.slice(0, start);
  const openRe = /<([A-Za-z_][\w:.-]*)([^>]*?)(\/?)>/y;
  let pos = start;
  function parseEl() {
    openRe.lastIndex = pos;
    const m = openRe.exec(text);
    if (!m) fail(`XML parse error at offset ${pos}`);
    pos = openRe.lastIndex;
    const el = { tag: m[1], attrs: m[2] };
    if (m[3]) { el.text = ''; el.selfClosing = true; return el; }
    const close = `</${el.tag}>`;
    const lt = text.indexOf('<', pos);
    if (lt < 0) fail('XML parse error: unexpected end');
    if (text.startsWith(close, lt)) { el.text = decodeXml(text.slice(pos, lt)); pos = lt + close.length; return el; }
    el.children = [];
    for (;;) {
      const next = text.indexOf('<', pos);
      if (next < 0) fail(`XML parse error: </${el.tag}> missing`);
      if (text.startsWith(close, next)) { pos = next + close.length; return el; }
      pos = next;
      el.children.push(parseEl());
    }
  }
  const root = parseEl();
  return { prolog, root, epilog: text.slice(pos) };
}

function writeEl(el, depth) {
  const ind = ' '.repeat(depth);
  if (el.children) {
    return `${ind}<${el.tag}${el.attrs}>\n${el.children.map((c) => writeEl(c, depth + 1) + '\n').join('')}${ind}</${el.tag}>`;
  }
  if (el.selfClosing || el.text === '') return `${ind}<${el.tag}${el.attrs}/>`;
  return `${ind}<${el.tag}${el.attrs}>${encodeXml(el.text)}</${el.tag}>`;
}
const writeXml = (doc) => doc.prolog + writeEl(doc.root, 0) + doc.epilog;

// XML element <-> plain JSON value.
//   leaf               -> string
//   only <item> kids   -> array
//   unique child tags  -> object
//   one repeated tag T -> { "T[]": [ ... ] }
//   anything else      -> { "#": [ [tag, value], ... ] }
function elToJson(el) {
  if (!el.children) return el.text;
  const tags = el.children.map((c) => c.tag);
  if (tags.every((t) => t === 'item')) return el.children.map(elToJson);
  if (new Set(tags).size === tags.length) {
    const o = {};
    for (const c of el.children) o[c.tag] = elToJson(c);
    return o;
  }
  if (tags.every((t) => t === tags[0])) return { [`${tags[0]}[]`]: el.children.map(elToJson) };
  return { '#': el.children.map((c) => [c.tag, elToJson(c)]) };
}
function jsonToEls(tag, v) {
  if (v === null || v === undefined) return [];
  if (typeof v !== 'object') return [{ tag, attrs: '', text: String(v) }];
  if (Array.isArray(v)) return [{ tag, attrs: '', children: v.flatMap((x) => jsonToEls('item', x)) }];
  const children = [];
  for (const [k, val] of Object.entries(v)) {
    if (k === '!') continue;
    if (k === '#') for (const [t, x] of val) children.push(...jsonToEls(t, x));
    else if (k.endsWith('[]')) for (const x of val) children.push(...jsonToEls(k.slice(0, -2), x));
    else children.push(...jsonToEls(k, val));
  }
  return [{ tag, attrs: '', children }];
}

const DEFAULT_ASX_ATTRS = ' xmlns:asx="http://www.sap.com/abapxml" version="1.0"';
const SERIALIZER_VERSION = { APIS: 'v2.0.0' };
const defaultHeader = (type) =>
  ` version="v1.0.0" serializer="LCL_OBJECT_${type}" serializer_version="${SERIALIZER_VERSION[type] || 'v1.0.0'}"`;

// Read an abapGit object XML into { header, values } (values = JSON of <asx:values>).
function readObjectXml(text) {
  const doc = parseXml(toLf(text));
  const asx = doc.root.tag === 'abapGit' ? doc.root.children?.[0] : doc.root;
  const vals = asx?.children?.[0];
  if (!asx || asx.tag !== 'asx:abap' || !vals || vals.tag !== 'asx:values') fail('unexpected abapGit XML structure');
  const values = {};
  if (vals.children) {
    const j = elToJson(vals);
    if (!isObj(j) || Object.keys(j).some((k) => k === '#' || k.endsWith('[]'))) fail('unsupported repeated top-level XML blocks');
    Object.assign(values, j);
  }
  return {
    values,
    header: doc.root.tag === 'abapGit' ? doc.root.attrs : null,
    asxAttrs: asx.attrs, prolog: doc.prolog, epilog: doc.epilog,
  };
}
function writeObjectXml(values, meta) {
  const valsEl = jsonToEls('asx:values', values)[0];
  const asx = { tag: 'asx:abap', attrs: meta.asxAttrs ?? DEFAULT_ASX_ATTRS, children: [valsEl] };
  const root = meta.header === null ? asx : { tag: 'abapGit', attrs: meta.header, children: [asx] };
  return writeXml({ prolog: meta.prolog ?? `${BOM}<?xml version="1.0" encoding="utf-8"?>\n`, root, epilog: meta.epilog ?? '\n' });
}

// ---------------------------------------------------------------------------
// Canonical field order (learned from abapGit output + DDIC structure order).
// Used to insert new fields at the place abapGit would write them.
// ---------------------------------------------------------------------------

const ORDER = {
  'CLAS:': ['VSEOCLASS', 'DESCRIPTIONS_CLASS', 'DESCRIPTIONS', 'DESCRIPTIONS_SUB', 'ATTRIBUTES', 'LINES', 'I18N_LINES', 'LONGTEXTS', 'TPOOL', 'I18N_TPOOL', 'SOTR', 'SOTR_USE'],
  'CLAS:VSEOCLASS': ['CLSNAME', 'VERSION', 'LANGU', 'DESCRIPT', 'CATEGORY', 'EXPOSURE', 'STATE', 'RELEASE', 'CLSFINAL', 'CLSABSTRCT', 'CLSCCINCL', 'FIXPT', 'UNICODE', 'CLSBCCAT', 'CLSBCTRANS', 'MSG_ID', 'REFCLSNAME', 'SHRM_ENABLED', 'DURATION_TYPE', 'RISK_LEVEL', 'WITH_UNIT_TESTS', 'CLSDEFINT'],
  'INTF:': ['VSEOINTERF', 'DESCRIPTIONS_INTERFACE', 'DESCRIPTIONS', 'DESCRIPTIONS_SUB', 'LINES', 'I18N_LINES', 'LONGTEXTS'],
  'INTF:VSEOINTERF': ['CLSNAME', 'VERSION', 'LANGU', 'DESCRIPT', 'EXPOSURE', 'STATE', 'RELEASE', 'CLSFINAL', 'CLSABSTRCT', 'UNICODE'],
  'DDLS:DDLS': ['DDLNAME', 'DDLANGUAGE', 'DDTEXT', 'SOURCE_TYPE', 'ABAP_LANGUAGE_VERSION'],
  'DCLS:DCLS': ['DCLNAME', 'DCLLANGUAGE', 'DDTEXT', 'ABAP_LANGUAGE_VERSION'],
  'DDLX:DDLX/METADATA': ['NAME', 'DESCRIPTION', 'MASTER_LANGUAGE', 'ABAP_LANGU_VERSION'],
  'SRVD:SRVD': ['NAME', 'TYPE', 'DESCRIPTION', 'LANGUAGE', 'MASTER_LANGUAGE', 'ABAP_LANGU_VERSION', 'SOURCE_URI', 'SOURCE_TYPE', 'SOURCE_ORIGIN_DESCRIPTION', 'SRVD_SOURCE_TYPE', 'SRVD_SOURCE_TYPE_DESC'],
  'BDEF:BDEF': ['NAME', 'TYPE', 'DESCRIPTION', 'DESCRIPTION_TEXT_LIMIT', 'LANGUAGE', 'LINKS', 'MASTER_LANGUAGE', 'ABAP_LANGU_VERSION', 'SOURCE_URI', 'SOURCE_TYPE', 'SOURCE_FIXED_POINT_ARITHMETIC', 'SOURCE_UNICODE_CHECKS_ACTIVE'],
  'BDEF:BDEF/LINKS/item': ['HREF', 'REL', 'TYPE', 'TITLE'],
  'PROG:': ['PROGDIR', 'DYNPROS', 'CUA', 'VARIS', 'TPOOL'],
  'PROG:PROGDIR': ['NAME', 'STATE', 'DBAPL', 'DBNA', 'CLAS', 'TYPE', 'SUBC', 'APPL', 'SECU', 'RSTAT', 'EDTX', 'FIXPT', 'SSET', 'LDBNAME', 'UCCHECK'],
  'PROG:TPOOL/item': ['ID', 'KEY', 'ENTRY', 'LENGTH'],
  'DEVC:DEVC': ['CTEXT', 'PACKKIND', 'SRV_CHECK'],
  'DTEL:': ['DD04V', 'DD04L_EXTRA', 'I18N_LANGS', 'DD04_TEXTS'],
  'DTEL:DD04V': ['ROLLNAME', 'DDLANGUAGE', 'DOMNAME', 'HEADLEN', 'SCRLEN1', 'SCRLEN2', 'SCRLEN3', 'DDTEXT', 'REPTEXT', 'SCRTEXT_S', 'SCRTEXT_M', 'SCRTEXT_L', 'DTELMASTER', 'DATATYPE', 'LENG', 'DECIMALS', 'OUTPUTLEN', 'LOWERCASE', 'SIGNFLAG', 'REFKIND', 'ABAP_LANGUAGE_VERSION'],
  'DOMA:': ['DD01V', 'DD07V_TAB', 'DD01L_EXTRA', 'I18N_LANGS', 'DD01_TEXTS', 'DD07_TEXTS'],
  'DOMA:DD01V': ['DOMNAME', 'DDLANGUAGE', 'DATATYPE', 'LENG', 'OUTPUTLEN', 'DECIMALS', 'LOWERCASE', 'SIGNFLAG', 'VALEXI', 'ENTITYTAB', 'CONVEXIT', 'DDTEXT', 'DOMMASTER', 'ABAP_LANGUAGE_VERSION'],
  'TABL:': ['DD02V', 'DD09L', 'DD03P_TABLE', 'DD05M_TABLE', 'DD08V_TABLE', 'TABL_EXTRAS', 'I18N_LANGS', 'DD02_TEXTS'],
  'TABL:DD02V': ['TABNAME', 'DDLANGUAGE', 'TABCLASS', 'CLIDEP', 'LANGDEP', 'DDTEXT', 'MASTERLANG', 'MAINFLAG', 'CONTFLAG', 'EXCLASS', 'ABAP_LANGUAGE_VERSION'],
  'MSAG:': ['T100A', 'T100', 'LONGTEXTS', 'T100_TEXTS', 'T100T'],
  'MSAG:T100A': ['ARBGB', 'MASTERLANG', 'STEXT'],
};

function orderOf(type, p) { return ORDER[`${type}:${p}`]; }
// Return a copy of obj whose keys follow the canonical order; unknown keys keep
// their relative position at the end.
function sortKeys(type, p, obj) {
  const ord = orderOf(type, p);
  if (!ord) return obj;
  const keys = Object.keys(obj);
  const rank = (k) => { const i = ord.indexOf(k); return i < 0 ? ord.length + keys.indexOf(k) : i; };
  const out = {};
  for (const k of [...keys].sort((a, b) => rank(a) - rank(b))) out[k] = obj[k];
  return out;
}
// Set (or delete with null/undefined) key in obj, inserting new keys in canonical position.
function put(type, p, obj, key, val) {
  if (val === undefined || val === null) { delete obj[key]; return obj; }
  if (key in obj) { obj[key] = val; return obj; }
  const ord = orderOf(type, p) || [];
  const ki = ord.indexOf(key);
  const entries = Object.entries(obj);
  let at = entries.length;
  if (ki >= 0) {
    const j = entries.findIndex(([k]) => { const r = ord.indexOf(k); return r > ki; });
    if (j >= 0) at = j;
  }
  entries.splice(at, 0, [key, val]);
  for (const k of Object.keys(obj)) delete obj[k];
  for (const [k, v] of entries) obj[k] = v;
  return obj;
}

// JSON merge patch with canonical key order; "!": "replace" replaces a node.
function mergePatch(type, p, base, patch) {
  if (!isObj(patch)) return clone(patch);
  if (patch['!'] === 'replace' || !isObj(base)) {
    const o = clone(patch); delete o['!'];
    return o;
  }
  const out = clone(base);
  for (const [k, v] of Object.entries(patch)) {
    if (k === '!') continue;
    const cp = p ? `${p}/${k}` : k;
    if (v === null) delete out[k];
    else if (isObj(v) && isObj(out[k])) out[k] = mergePatch(type, cp, out[k], v);
    else put(type, p, out, k, isObj(v) ? mergePatch(type, cp, undefined, v) : clone(v));
  }
  return out;
}
function diffPatch(base, actual) {
  const patch = {};
  for (const [k, v] of Object.entries(actual)) {
    if (!(k in base)) patch[k] = clone(v);
    else if (deepEqual(base[k], v)) continue;
    else if (isObj(base[k]) && isObj(v)) patch[k] = diffPatch(base[k], v);
    else patch[k] = clone(v);
  }
  for (const k of Object.keys(base)) if (!(k in actual)) patch[k] = null;
  return patch;
}

// ---------------------------------------------------------------------------
// Repository: .abapgit.xml, folder logic, object index
// ---------------------------------------------------------------------------

const LANG_ISO = { E: 'EN', D: 'DE', F: 'FR', S: 'ES', I: 'IT', J: 'JA', 1: 'ZH', P: 'PT', R: 'RU', K: 'DA', N: 'NL', L: 'PL', V: 'SV', O: 'NO', U: 'FI', M: 'MS', T: 'TR', C: 'CS', H: 'HR', Q: 'SK', 5: 'SL' };

function nameToFile(name) {
  return name.toLowerCase().replace(/[^a-z0-9_#$\-/ ]/g, (c) => '%' + c.charCodeAt(0).toString(16).padStart(2, '0'))
    .replace(/\//g, '#');
}
function fileToName(s) {
  return decodeURIComponent(s.replace(/#/g, '/').replace(/%(?![0-9a-fA-F]{2})/g, '%25')).toUpperCase();
}

class Repo {
  constructor(root, opts = {}) {
    this.root = path.resolve(root);
    const cfgFile = path.join(this.root, '.abapgit.xml');
    if (!fs.existsSync(cfgFile)) fail(`no .abapgit.xml in ${this.root}`);
    const cfg = readObjectXml(fs.readFileSync(cfgFile, 'utf8')).values.DATA || {};
    this.startingFolder = cfg.STARTING_FOLDER || '/src/';
    this.folderLogic = cfg.FOLDER_LOGIC || 'PREFIX';
    this.lang1 = cfg.MASTER_LANGUAGE || 'E';
    this.lang2 = LANG_ISO[this.lang1] || 'EN';
    const i18n = cfg.I18N_LANGUAGES;
    this.i18nLangs = (Array.isArray(i18n) ? i18n : i18n ? Object.values(i18n).flat() : []).map((l) => String(l).toLowerCase());
    this.useLxe = cfg.USE_LXE === 'X';
    this.srcRoot = path.join(this.root, ...this.startingFolder.split('/').filter(Boolean));
    this.rootPackage = opts.rootPackage || null;
    this.cache = new Map();
    this.scan();
  }

  scan() {
    this.objects = new Map(); // key TYPE:NAME -> { type, name, dir, files: Map(suffix -> abs path) }
    this.pkgDirs = new Map(); // package -> dir
    this.dirPkg = new Map(); // dir -> package
    if (!fs.existsSync(this.srcRoot)) fail(`starting folder ${this.srcRoot} does not exist`);
    const firstLevel = fs.readdirSync(this.srcRoot, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => e.name);
    if (!this.rootPackage) {
      if (this.folderLogic === 'FULL' && firstLevel.length) {
        let prefix = firstLevel[0].toUpperCase();
        for (const n of firstLevel) while (!n.toUpperCase().startsWith(prefix)) prefix = prefix.slice(0, -1);
        this.rootPackage = prefix.replace(/_+$/, '') || '$ROOT';
      } else this.rootPackage = '$ROOT';
      this.rootPackageInferred = true;
    }
    const walk = (dir, pkg) => {
      this.pkgDirs.set(pkg, dir); this.dirPkg.set(dir, pkg);
      for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        const abs = path.join(dir, e.name);
        if (e.isDirectory()) { walk(abs, this.childPackage(pkg, e.name)); continue; }
        const dot = e.name.indexOf('.');
        if (dot <= 0) continue;
        const rest = e.name.slice(dot + 1);
        const type = rest.split('.')[0].toUpperCase();
        const suffix = rest.slice(type.length + 1);
        if (!suffix) continue;
        const name = e.name.slice(0, dot) === 'package' && type === 'DEVC' ? pkg : fileToName(e.name.slice(0, dot));
        const key = `${type}:${name}`;
        let o = this.objects.get(key);
        if (!o) { o = { type, name, dir, files: new Map() }; this.objects.set(key, o); }
        if (o.dir !== dir) fail(`object ${key} exists in two folders: ${o.dir} and ${dir}`);
        o.files.set(suffix, abs);
      }
    };
    walk(this.srcRoot, this.rootPackage);
  }

  childPackage(parentPkg, folder) {
    const f = fileToName(folder);
    if (this.folderLogic === 'FULL') return f;
    return `${parentPkg}_${f}`;
  }
  folderFor(pkg, parentPkg) {
    if (this.folderLogic === 'FULL') return nameToFile(pkg);
    if (!pkg.startsWith(parentPkg + '_')) fail(`package ${pkg} must start with ${parentPkg}_ (folder logic ${this.folderLogic})`);
    return nameToFile(pkg.slice(parentPkg.length + 1));
  }
  get(type, name) { return this.objects.get(`${type}:${name}`); }
  packageOf(o) { return this.dirPkg.get(o.dir); }
  values(o) {
    const f = o.files.get('xml');
    if (!f) return null;
    const stat = fs.statSync(f);
    const stamp = `${stat.mtimeMs}/${stat.size}`;
    const c = this.cache.get(f);
    if (c && c.stamp === stamp) return c.x;
    const x = readObjectXml(fs.readFileSync(f, 'utf8'));
    this.cache.set(f, { stamp, x });
    return x;
  }
  // ABAP language version used by nearby objects: 'cloud' | 'standard'.
  // Votes over the same package first, then over the subtree of each parent package.
  siblingLanguageVersion(dir, excludeKey) {
    for (let d = dir, first = true; d && d.startsWith(this.srcRoot); d = path.dirname(d), first = false) {
      let cloud = 0; let standard = 0;
      for (const [k, o] of this.objects) {
        if (k === excludeKey || !HANDLERS[o.type]?.lvOf) continue;
        if (first ? o.dir !== d : !(o.dir === d || o.dir.startsWith(d + path.sep))) continue;
        let x;
        try { x = this.values(o); } catch { continue; }
        if (!x) continue;
        if (HANDLERS[o.type].lvOf(x.values) === '5') cloud++; else standard++;
      }
      if (cloud || standard) return cloud >= standard ? 'cloud' : 'standard';
      if (d === this.srcRoot) break;
    }
    return 'cloud';
  }
}

// ---------------------------------------------------------------------------
// Source helpers
// ---------------------------------------------------------------------------

function stripAbapComments(src) {
  return src.split(/\r?\n/).filter((l) => !/^\*/.test(l)).map((l) => l.replace(/"[^']*$/, '')).join('\n');
}
function stripCdsComments(src) {
  return src.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/.*$/gm, '').replace(/--.*$/gm, '');
}
// The CLASS <name> DEFINITION ... . statement of the global class.
function classDefinition(src, name) {
  const s = stripAbapComments(src || '');
  const re = new RegExp(`\\bclass\\s+${name.replace(/\//g, '\\/')}\\s+definition\\b[^.]*\\.`, 'i');
  const m = re.exec(s);
  return m ? m[0].replace(/\s+/g, ' ') : '';
}
const DURATION = { short: '12', medium: '24', long: '36' };
const RISK = { harmless: '11', dangerous: '22', critical: '33' };

function ddlsSourceType(src) {
  const s = stripCdsComments(src || '').replace(/@\w[\w.]*\s*:\s*(\{[^}]*\}|\[[^\]]*\]|'[^']*'|[^\s,]+)/g, ' ');
  const m = /\b(define|extend)\b([\s\w]*?)\b(view\s+entity|view|table\s+function|abstract\s+entity|custom\s+entity|hierarchy|entity)\b/i.exec(s);
  if (!m) return null;
  const kind = m[3].toLowerCase().replace(/\s+/g, ' ');
  if (m[1].toLowerCase() === 'extend') return kind === 'view entity' ? 'X' : 'E';
  if (kind === 'abstract entity') return 'A';
  if (kind === 'custom entity') return 'Q';
  if (kind === 'table function') return 'F';
  if (kind === 'hierarchy') return 'H';
  if (kind === 'view') return 'V';
  if (/\bas\s+projection\s+on\b/i.test(s)) return 'P';
  return 'W';
}

function lvValue(lv, cloudVal, standardVal) {
  if (lv === undefined || lv === null) return undefined;
  if (lv === 'cloud') return cloudVal;
  if (lv === 'standard') return standardVal;
  return String(lv) === '' ? undefined : String(lv);
}

// ---------------------------------------------------------------------------
// Translations (.po) - only the object description entry is generated
// ---------------------------------------------------------------------------

const poEsc = (s) => s.replace(/\\/g, '\\\\').replace(/"/g, '\\"');
const PO_HEADER = '#, fuzzy\nmsgid ""\nmsgstr ""\n"MIME-Version: 1.0\\n"\n"Content-Type: text/plain; charset=UTF-8\\n"\n"Content-Transfer-Encoding: 8bit\\n"\n';
function poWithEntry(ref, msgid, msgstr) {
  return `${PO_HEADER}\n#: ${ref}\nmsgid "${poEsc(msgid)}"\nmsgstr "${poEsc(msgstr)}"\n`;
}
// Replace msgid/msgstr of the entry whose reference starts with refPrefix.
function poUpdateEntry(po, refPrefix, msgid, msgstr) {
  const blocks = po.split('\n\n');
  let hit = false;
  const out = blocks.map((b) => {
    const lines = b.split('\n');
    if (!lines.some((l) => l.startsWith(`#: ${refPrefix}`))) return b;
    if (lines.filter((l) => l.startsWith('#: ')).length > 1) return b; // shared entry - leave it
    hit = true;
    return lines.map((l) => {
      if (msgid !== undefined && l.startsWith('msgid ')) return `msgid "${poEsc(msgid)}"`;
      if (msgstr !== undefined && l.startsWith('msgstr ')) return `msgstr "${poEsc(msgstr)}"`;
      return l;
    }).join('\n');
  });
  return hit ? out.join('\n\n') : null;
}

// ---------------------------------------------------------------------------
// Object type handlers
//   sources:  JSON key -> file suffix
//   build(values|null, obj, ctx) -> values   (null = new object: build template)
//   extract(values, out)                     (deserialize: friendly fields)
//   lvOf(values) -> raw language version     (sibling detection)
//   po: { ref(name), descr: true }           (description entry in .po)
// ---------------------------------------------------------------------------

function needDescription(o, ctx) {
  if (o.description === undefined) fail(`${ctx.type} ${ctx.name}: "description" is required for a new object`);
  return o.description;
}
function needSource(o, ctx, key = 'source') {
  if (typeof o[key] !== 'string' || !o[key]) fail(`${ctx.type} ${ctx.name}: "${key}" is required for a new object`);
  return o[key];
}

function classLike(type, mainTag, descrBlock) {
  return {
    sources: type === 'CLAS'
      ? { source: 'abap', localsDef: 'locals_def.abap', localsImp: 'locals_imp.abap', macros: 'macros.abap', testclasses: 'testclasses.abap' }
      : { source: 'abap' },
    abap: true,
    po: { ref: (n) => `${type}/${n}/CLASS 00001, maxlen=60`, refPrefix: (n) => `${type}/${n}/CLASS 00001` },
    lvOf: (v) => v[mainTag]?.UNICODE,
    build(v, o, c) {
      if (!v) {
        const m = { CLSNAME: c.name, LANGU: c.lang1, DESCRIPT: needDescription(o, c) };
        if (type === 'INTF') m.EXPOSURE = '2';
        m.STATE = '1';
        if (type === 'CLAS') {
          const def = classDefinition(needSource(o, c), c.name);
          let mm;
          if ((mm = /\bfor behavior of ([\w/]+)/i.exec(def))) { m.CATEGORY = '06'; m.CLSDEFINT = mm[1].toUpperCase(); }
          else if ((mm = /\bfor events of ([\w/]+)/i.exec(def))) { m.CATEGORY = '07'; m.CLSDEFINT = mm[1].toUpperCase(); }
          else if (/\bfor testing\b/i.test(def)) {
            m.CATEGORY = '05';
            if ((mm = /\bduration (short|medium|long)\b/i.exec(def))) m.DURATION_TYPE = DURATION[mm[1].toLowerCase()];
            if ((mm = /\brisk level (harmless|dangerous|critical)\b/i.exec(def))) m.RISK_LEVEL = RISK[mm[1].toLowerCase()];
          } else if (/\binheriting from \/?\w*cx_/i.test(def)) m.CATEGORY = '40';
          m.CLSCCINCL = 'X';
          m.FIXPT = 'X';
        }
        m.UNICODE = lvValue(c.lv, '5', 'X');
        if (type === 'CLAS' && o.testclasses) m.WITH_UNIT_TESTS = 'X';
        v = { [mainTag]: sortKeys(type, mainTag, Object.fromEntries(Object.entries(m).filter(([, x]) => x !== undefined))) };
        if (o.descriptionDe) v[descrBlock] = { SEOCLASSTX: { LANGU: 'D', DESCRIPT: o.descriptionDe } };
        return v;
      }
      v = clone(v);
      const m = v[mainTag] || fail(`${type} ${c.name}: <${mainTag}> missing in XML`);
      if (o.description !== undefined) put(type, mainTag, m, 'DESCRIPT', o.description);
      if (o.abapLanguageVersion !== undefined) put(type, mainTag, m, 'UNICODE', lvValue(o.abapLanguageVersion, '5', 'X'));
      if (type === 'CLAS' && o.testclasses !== undefined) put(type, mainTag, m, 'WITH_UNIT_TESTS', o.testclasses ? 'X' : null);
      if (o.descriptionDe !== undefined) {
        if (!o.descriptionDe) delete v[descrBlock];
        else {
          const tx = v[descrBlock]?.SEOCLASSTX;
          if (isObj(tx)) tx.DESCRIPT = o.descriptionDe;
          else if (v[descrBlock]?.['SEOCLASSTX[]']) {
            const d = v[descrBlock]['SEOCLASSTX[]'].find((x) => x.LANGU === 'D');
            if (d) d.DESCRIPT = o.descriptionDe; else v[descrBlock]['SEOCLASSTX[]'].push({ LANGU: 'D', DESCRIPT: o.descriptionDe });
          } else Object.assign(v, sortKeys(type, '', { ...v, [descrBlock]: { SEOCLASSTX: { LANGU: 'D', DESCRIPT: o.descriptionDe } } }));
        }
      }
      return sortKeys(type, '', v);
    },
    extract(v, out) {
      out.description = v[mainTag]?.DESCRIPT;
      const tx = v[descrBlock]?.SEOCLASSTX;
      if (isObj(tx) && tx.LANGU === 'D' && Object.keys(v[descrBlock]).length === 1) out.descriptionDe = tx.DESCRIPT;
    },
  };
}

function cdsLike(type, suffix, spec) {
  return { sources: { source: suffix }, ...spec };
}

const HANDLERS = {
  CLAS: classLike('CLAS', 'VSEOCLASS', 'DESCRIPTIONS_CLASS'),
  INTF: classLike('INTF', 'VSEOINTERF', 'DESCRIPTIONS_INTERFACE'),

  PROG: {
    sources: { source: 'abap' },
    abap: true,
    lvOf: (v) => v.PROGDIR?.UCCHECK,
    build(v, o, c) {
      const isNew = !v;
      if (isNew) {
        needSource(o, c);
        // DBAPL/DBNA/LDBNAME: defaults the system sets for new reports/includes
        const subc = String(o.programType || '1').toUpperCase();
        v = { PROGDIR: sortKeys('PROG', 'PROGDIR', Object.fromEntries(Object.entries({
          NAME: c.name, DBAPL: 'S', DBNA: subc === 'I' ? 'D$' : undefined, SUBC: subc, FIXPT: 'X', LDBNAME: 'D$S', UCCHECK: lvValue(o.abapLanguageVersion ?? 'standard', '5', 'X'), // reports are never ABAP Cloud by default
        }).filter(([, x]) => x !== undefined))) };
        if (o.description === undefined && o.texts === undefined && o.programType !== 'I') fail(`PROG ${c.name}: "description" (report title) is required for a new object`);
      } else v = clone(v);
      if (o.abapLanguageVersion !== undefined && !isNew) put('PROG', 'PROGDIR', v.PROGDIR, 'UCCHECK', lvValue(o.abapLanguageVersion, '5', 'X'));
      if (o.programType !== undefined && !isNew) put('PROG', 'PROGDIR', v.PROGDIR, 'SUBC', String(o.programType).toUpperCase());
      if (o.description !== undefined || o.texts !== undefined) {
        const old = Array.isArray(v.TPOOL) ? v.TPOOL : [];
        let items = old;
        if (o.texts !== undefined) {
          items = [...old.filter((x) => x.ID === 'R'), ...(o.texts || []).map(([id, key, entry, length]) => {
            const it = { ID: id };
            if (key) it.KEY = key;
            it.ENTRY = entry;
            it.LENGTH = String(length ?? (entry.length + (id === 'S' ? 8 : 0)));
            return it;
          })];
        }
        if (o.description !== undefined) {
          const r = { ID: 'R', ENTRY: o.description, LENGTH: String(o.description.length) };
          const i = items.findIndex((x) => x.ID === 'R');
          if (i >= 0) items = items.map((x, j) => (j === i ? { ...x, ENTRY: o.description, LENGTH: r.LENGTH } : x));
          else items = [r, ...items];
        }
        if (items.length) v.TPOOL = items; else delete v.TPOOL;
      }
      return sortKeys('PROG', '', v);
    },
    extract(v, out) {
      if (v.PROGDIR?.SUBC && v.PROGDIR.SUBC !== '1') out.programType = v.PROGDIR.SUBC;
      if (!Array.isArray(v.TPOOL)) return;
      const r = v.TPOOL.filter((x) => x.ID === 'R');
      if (r.length === 1 && v.TPOOL[0] === r[0] && Object.keys(r[0]).join() === 'ID,ENTRY,LENGTH') out.description = r[0].ENTRY;
      const rest = v.TPOOL.filter((x) => x.ID !== 'R');
      if (rest.length && rest.every((x) => Object.keys(x).every((k) => ['ID', 'KEY', 'ENTRY', 'LENGTH'].includes(k)) && typeof x.ENTRY === 'string')) {
        out.texts = rest.map((x) => {
          const t = [x.ID, x.KEY || '', x.ENTRY];
          if (x.LENGTH !== String(x.ENTRY.length + (x.ID === 'S' ? 8 : 0))) t.push(Number(x.LENGTH));
          return t;
        });
      }
    },
  },

  DDLS: cdsLike('DDLS', 'asddls', {
    po: { ref: (n) => `DDLT/${n}/00001 DDDDLSRCT, maxlen=60`, refPrefix: (n) => `DDLT/${n}/00001 DDDDLSRCT` },
    lvOf: (v) => v.DDLS?.ABAP_LANGUAGE_VERSION,
    build(v, o, c) {
      if (!v) {
        const st = o.sourceType || ddlsSourceType(needSource(o, c)) || fail(`DDLS ${c.name}: cannot determine SOURCE_TYPE from source; give "sourceType"`);
        return { DDLS: sortKeys('DDLS', 'DDLS', Object.fromEntries(Object.entries({
          DDLNAME: c.name, DDLANGUAGE: c.lang1, DDTEXT: needDescription(o, c), SOURCE_TYPE: st,
          ABAP_LANGUAGE_VERSION: lvValue(c.lv, '5', undefined),
        }).filter(([, x]) => x !== undefined))) };
      }
      v = clone(v);
      if (o.description !== undefined) put('DDLS', 'DDLS', v.DDLS, 'DDTEXT', o.description);
      if (o.sourceType !== undefined) put('DDLS', 'DDLS', v.DDLS, 'SOURCE_TYPE', o.sourceType);
      if (o.abapLanguageVersion !== undefined) put('DDLS', 'DDLS', v.DDLS, 'ABAP_LANGUAGE_VERSION', lvValue(o.abapLanguageVersion, '5', null));
      return v;
    },
    extract(v, out) { out.description = v.DDLS?.DDTEXT; },
  }),

  DCLS: cdsLike('DCLS', 'asdcls', {
    lvOf: (v) => v.DCLS?.ABAP_LANGUAGE_VERSION,
    build(v, o, c) {
      if (!v) {
        needSource(o, c);
        return { DCLS: Object.fromEntries(Object.entries({
          DCLNAME: c.name, DCLLANGUAGE: c.lang1, DDTEXT: needDescription(o, c), ABAP_LANGUAGE_VERSION: lvValue(c.lv, '5', undefined),
        }).filter(([, x]) => x !== undefined)) };
      }
      v = clone(v);
      if (o.description !== undefined) put('DCLS', 'DCLS', v.DCLS, 'DDTEXT', o.description);
      if (o.abapLanguageVersion !== undefined) put('DCLS', 'DCLS', v.DCLS, 'ABAP_LANGUAGE_VERSION', lvValue(o.abapLanguageVersion, '5', null));
      return v;
    },
    extract(v, out) { out.description = v.DCLS?.DDTEXT; },
  }),

  DDLX: cdsLike('DDLX', 'asddlxs', {
    lvOf: (v) => v.DDLX?.METADATA?.ABAP_LANGU_VERSION,
    build(v, o, c) {
      if (!v) {
        needSource(o, c);
        return { DDLX: { METADATA: Object.fromEntries(Object.entries({
          NAME: c.name, DESCRIPTION: needDescription(o, c), MASTER_LANGUAGE: c.lang2, ABAP_LANGU_VERSION: lvValue(c.lv, '5', undefined),
        }).filter(([, x]) => x !== undefined)) } };
      }
      v = clone(v);
      const m = v.DDLX?.METADATA || fail(`DDLX ${c.name}: <METADATA> missing`);
      if (o.description !== undefined) put('DDLX', 'DDLX/METADATA', m, 'DESCRIPTION', o.description);
      if (o.abapLanguageVersion !== undefined) put('DDLX', 'DDLX/METADATA', m, 'ABAP_LANGU_VERSION', lvValue(o.abapLanguageVersion, '5', null));
      return v;
    },
    extract(v, out) { out.description = v.DDLX?.METADATA?.DESCRIPTION; },
  }),

  SRVD: cdsLike('SRVD', 'srvdsrv', {
    lvOf: (v) => v.SRVD?.ABAP_LANGU_VERSION,
    build(v, o, c) {
      if (!v) {
        needSource(o, c);
        const lower = nameToFile(c.name);
        return { SRVD: Object.fromEntries(Object.entries({
          NAME: c.name, TYPE: 'SRVD/SRV', DESCRIPTION: needDescription(o, c), LANGUAGE: c.lang2, MASTER_LANGUAGE: c.lang2,
          ABAP_LANGU_VERSION: lvValue(c.lv, '5', undefined), SOURCE_URI: `./${lower}/source/main`, SOURCE_TYPE: 'ABAP_SOURCE',
          SOURCE_ORIGIN_DESCRIPTION: 'ABAP Development Tools', SRVD_SOURCE_TYPE: 'S', SRVD_SOURCE_TYPE_DESC: 'Definition',
        }).filter(([, x]) => x !== undefined)) };
      }
      v = clone(v);
      if (o.description !== undefined) put('SRVD', 'SRVD', v.SRVD, 'DESCRIPTION', o.description);
      if (o.abapLanguageVersion !== undefined) put('SRVD', 'SRVD', v.SRVD, 'ABAP_LANGU_VERSION', lvValue(o.abapLanguageVersion, '5', null));
      return v;
    },
    extract(v, out) { out.description = v.SRVD?.DESCRIPTION; },
  }),

  BDEF: cdsLike('BDEF', 'asbdef', {
    lvOf: (v) => v.BDEF?.ABAP_LANGU_VERSION,
    build(v, o, c) {
      if (!v) {
        const src = needSource(o, c);
        const lv = lvValue(c.lv, '5', 'X');
        return { BDEF: Object.fromEntries(Object.entries({
          NAME: c.name, TYPE: 'BDEF/BDO', DESCRIPTION: needDescription(o, c), DESCRIPTION_TEXT_LIMIT: '60', LANGUAGE: c.lang2,
          LINKS: bdefLinks(c.name, src, lv), MASTER_LANGUAGE: c.lang2, ABAP_LANGU_VERSION: lv,
          SOURCE_URI: `./${nameToFile(c.name)}/source/main`, SOURCE_TYPE: 'ABAP_SOURCE',
          SOURCE_FIXED_POINT_ARITHMETIC: 'true', SOURCE_UNICODE_CHECKS_ACTIVE: 'true',
        }).filter(([, x]) => x !== undefined)) };
      }
      v = clone(v);
      if (o.description !== undefined) put('BDEF', 'BDEF', v.BDEF, 'DESCRIPTION', o.description);
      if (o.abapLanguageVersion !== undefined) put('BDEF', 'BDEF', v.BDEF, 'ABAP_LANGU_VERSION', lvValue(o.abapLanguageVersion, '5', 'X'));
      return v;
    },
    extract(v, out) { out.description = v.BDEF?.DESCRIPTION; },
  }),

  DEVC: {
    sources: {},
    build(v, o, c) {
      if (!v) {
        // other DEVC fields (PACKKIND, SRV_CHECK, ...) only via "xml"
        return { DEVC: { CTEXT: needDescription(o, c) } };
      }
      v = clone(v);
      if (o.description !== undefined) put('DEVC', 'DEVC', v.DEVC, 'CTEXT', o.description);
      return v;
    },
    extract(v, out) { out.description = v.DEVC?.CTEXT; },
  },

  // --- small DDIC objects ---------------------------------------------------
  // DTEL: "domain": "ZDOMA"  or  "dataType": "CHAR", "length": 30 [, "decimals": 0]
  //       "labels": { "short": "..", "medium": "..", "long": "..", "heading": ".." }
  DTEL: {
    sources: {},
    lvOf: (v) => v.DD04V?.ABAP_LANGUAGE_VERSION,
    build(v, o, c) {
      const isNew = !v;
      v = clone(v) || {};
      const m = v.DD04V || (v.DD04V = {});
      const P = (k, x) => put('DTEL', 'DD04V', m, k, x);
      if (isNew) {
        needDescription(o, c);
        if (!o.domain && !o.dataType) fail(`DTEL ${c.name}: "domain" or "dataType" + "length" is required for a new object`);
        Object.assign(m, { ROLLNAME: c.name, DDLANGUAGE: c.lang1, HEADLEN: '55', SCRLEN1: '10', SCRLEN2: '20', SCRLEN3: '40', DTELMASTER: c.lang1 });
        const lv = lvValue(c.lv, '5', undefined);
        P('ABAP_LANGUAGE_VERSION', lv);
        if (lv) v.DD04L_EXTRA = { ABAP_LANGUAGE_VERSION: lv };
      }
      if (o.description !== undefined) P('DDTEXT', o.description);
      const l = o.labels || {};
      if (l.heading !== undefined) P('REPTEXT', l.heading);
      if (l.short !== undefined) P('SCRTEXT_S', l.short);
      if (l.medium !== undefined) P('SCRTEXT_M', l.medium);
      if (l.long !== undefined) P('SCRTEXT_L', l.long);
      if (o.domain !== undefined) {
        P('DOMNAME', o.domain ? String(o.domain).toUpperCase() : null);
        P('REFKIND', o.domain ? 'D' : null);
        if (o.domain) for (const k of ['DATATYPE', 'LENG', 'DECIMALS', 'OUTPUTLEN']) delete m[k];
      }
      if (o.dataType !== undefined) {
        const dt = String(o.dataType).toUpperCase();
        P('DATATYPE', dt);
        P('LENG', o.length !== undefined ? String(o.length).padStart(6, '0') : null);
        P('DECIMALS', o.decimals ? String(o.decimals).padStart(6, '0') : null);
        if (['CHAR', 'NUMC'].includes(dt) && o.length !== undefined) P('OUTPUTLEN', String(o.length).padStart(6, '0'));
      }
      if (o.abapLanguageVersion !== undefined && !isNew) {
        const lv = lvValue(o.abapLanguageVersion, '5', null);
        P('ABAP_LANGUAGE_VERSION', lv);
        if (lv) v.DD04L_EXTRA = { ABAP_LANGUAGE_VERSION: lv }; else delete v.DD04L_EXTRA;
      }
      return sortKeys('DTEL', '', v);
    },
    extract(v, out) {
      const m = v.DD04V || {};
      out.description = m.DDTEXT;
      if (m.DOMNAME) out.domain = m.DOMNAME;
      else if (m.DATATYPE) {
        out.dataType = m.DATATYPE;
        if (m.LENG) out.length = Number(m.LENG);
        if (m.DECIMALS) out.decimals = Number(m.DECIMALS);
      }
      const labels = {};
      if (m.SCRTEXT_S !== undefined) labels.short = m.SCRTEXT_S;
      if (m.SCRTEXT_M !== undefined) labels.medium = m.SCRTEXT_M;
      if (m.SCRTEXT_L !== undefined) labels.long = m.SCRTEXT_L;
      if (m.REPTEXT !== undefined) labels.heading = m.REPTEXT;
      if (Object.keys(labels).length) out.labels = labels;
    },
  },

  // DOMA: "dataType": "CHAR", "length": 2 [, "decimals"], "lowercase": true,
  //       "values": [["ST", "Started"], ["FI", "Finished"]]
  DOMA: {
    sources: {},
    lvOf: (v) => v.DD01V?.ABAP_LANGUAGE_VERSION,
    build(v, o, c) {
      const isNew = !v;
      v = clone(v) || {};
      const m = v.DD01V || (v.DD01V = {});
      const P = (k, x) => put('DOMA', 'DD01V', m, k, x);
      if (isNew) {
        needDescription(o, c);
        if (!o.dataType) fail(`DOMA ${c.name}: "dataType" and "length" are required for a new object`);
        Object.assign(m, { DOMNAME: c.name, DDLANGUAGE: c.lang1, DOMMASTER: c.lang1 });
        const lv = lvValue(c.lv, '5', undefined);
        P('ABAP_LANGUAGE_VERSION', lv);
        if (lv) v.DD01L_EXTRA = { ABAP_LANGUAGE_VERSION: lv };
      }
      if (o.description !== undefined) P('DDTEXT', o.description);
      if (o.dataType !== undefined) P('DATATYPE', String(o.dataType).toUpperCase());
      if (o.length !== undefined) { P('LENG', String(o.length).padStart(6, '0')); P('OUTPUTLEN', String(o.outputLength ?? o.length).padStart(6, '0')); }
      if (o.decimals !== undefined) P('DECIMALS', o.decimals ? String(o.decimals).padStart(6, '0') : null);
      if (o.lowercase !== undefined) P('LOWERCASE', o.lowercase ? 'X' : null);
      if (o.values !== undefined) {
        const vals = (o.values || []).map(([val, text], i) => ({ VALPOS: String(i + 1).padStart(4, '0'), DDLANGUAGE: c.lang1, DOMVALUE_L: String(val), DDTEXT: text }));
        P('VALEXI', vals.length ? 'X' : null);
        if (vals.length) v.DD07V_TAB = vals.length === 1 ? { DD07V: vals[0] } : { 'DD07V[]': vals }; else delete v.DD07V_TAB;
      }
      if (o.abapLanguageVersion !== undefined && !isNew) {
        const lv = lvValue(o.abapLanguageVersion, '5', null);
        P('ABAP_LANGUAGE_VERSION', lv);
        if (lv) v.DD01L_EXTRA = { ABAP_LANGUAGE_VERSION: lv }; else delete v.DD01L_EXTRA;
      }
      return sortKeys('DOMA', '', v);
    },
    extract(v, out) {
      const m = v.DD01V || {};
      out.description = m.DDTEXT;
      if (m.DATATYPE) out.dataType = m.DATATYPE;
      if (m.LENG) out.length = Number(m.LENG);
      if (m.OUTPUTLEN && m.OUTPUTLEN !== m.LENG) out.outputLength = Number(m.OUTPUTLEN);
      if (m.DECIMALS) out.decimals = Number(m.DECIMALS);
      if (m.LOWERCASE === 'X') out.lowercase = true;
      const t = v.DD07V_TAB;
      const vals = t ? (t.DD07V ? [t.DD07V] : t['DD07V[]']) : null;
      if (vals && vals.every((x, i) => Object.keys(x).join() === 'VALPOS,DDLANGUAGE,DOMVALUE_L,DDTEXT' && x.VALPOS === String(i + 1).padStart(4, '0'))) {
        out.values = vals.map((x) => [x.DOMVALUE_L, x.DDTEXT]);
      }
    },
  },

  // MSAG: "messages": { "001": "Text &1", "002": "..." }
  MSAG: {
    sources: {},
    build(v, o, c) {
      const isNew = !v;
      v = clone(v) || {};
      if (isNew) v.T100A = { ARBGB: c.name, MASTERLANG: c.lang1, STEXT: needDescription(o, c) };
      else if (o.description !== undefined) put('MSAG', 'T100A', v.T100A || (v.T100A = {}), 'STEXT', o.description);
      if (o.messages !== undefined) {
        const msgs = Object.entries(o.messages || {}).sort(([a], [b]) => a.localeCompare(b))
          .map(([nr, text]) => ({ SPRSL: c.lang1, ARBGB: c.name, MSGNR: String(nr).padStart(3, '0'), TEXT: text }));
        if (msgs.length) v.T100 = msgs.length === 1 ? { T100: msgs[0] } : { 'T100[]': msgs }; else delete v.T100;
      }
      return sortKeys('MSAG', '', v);
    },
    extract(v, out) {
      out.description = v.T100A?.STEXT;
      const t = v.T100;
      const msgs = t ? (t.T100 ? [t.T100] : t['T100[]']) : null;
      if (msgs && msgs.every((x) => Object.keys(x).join() === 'SPRSL,ARBGB,MSGNR,TEXT')) {
        out.messages = Object.fromEntries(msgs.map((x) => [x.MSGNR, x.TEXT]));
      }
    },
  },
};

// Simple description mapping for types handled generically (XML as JSON).
const GENERIC_DESCR = {
  TABL: ['DD02V', 'DDTEXT'],
  SRVB: ['SRVB', 'METADATA', 'DESCRIPTION'], SUSO: ['TOBJ', 'TOBJT', 'TTEXT'],
};
function genericHandler(type) {
  const dp = GENERIC_DESCR[type];
  return {
    sources: {},
    generic: true,
    build(v, o, c) {
      v = clone(v) || {};
      if (o.xml !== undefined) v = mergePatch(type, '', v, o.xml);
      if (dp && o.description !== undefined) {
        let node = v;
        for (const k of dp.slice(0, -1)) node = isObj(node[k]) ? node[k] : fail(`${type} ${c.name}: cannot set description, <${k}> missing - give "xml"`);
        put(type, dp.slice(0, -1).join('/'), node, dp.at(-1), o.description);
      }
      return v;
    },
    extract(v, out) {
      if (!dp) return;
      let node = v;
      for (const k of dp) node = node?.[k];
      if (typeof node === 'string') out.description = node;
    },
  };
}
const handlerFor = (type) => HANDLERS[type] || genericHandler(type);

function bdefLinks(name, src, lv) {
  const n = nameToFile(name);
  const links = [{ HREF: `./${n}/source/main/versions`, REL: 'http://www.sap.com/adt/relations/versions', TITLE: 'Historic versions' }];
  if (lv !== '5') {
    links.push({
      HREF: `/sap/bc/adt/repository/informationsystem/abaplanguageversions?uri=%2Fsap%2Fbc%2Fadt%2Fbo%2Fbehaviordefinitions%2F${encodeURIComponent(n).toLowerCase()}`,
      REL: 'http://www.sap.com/adt/relations/informationsystem/abaplanguageversions',
      TYPE: 'application/vnd.sap.adt.nameditems.v1+xml', TITLE: 'Allowed ABAP language versions',
    });
  }
  links.push({ HREF: `./${n}/source/main`, REL: 'http://www.sap.com/adt/relations/source', TYPE: 'text/plain', TITLE: 'Source Content' });
  links.push({ HREF: `./${n}/source/main`, REL: 'http://www.sap.com/adt/relations/source', TYPE: 'text/html', TITLE: 'Source Content (HTML)' });
  const s = stripCdsComments(src);
  const head = s.split(/\bdefine\s+behavior\b|\bextend\s+behavior\b/i)[0];
  if (/\bextensible\b/i.test(head)) {
    links.push({ HREF: `./${n}/enhancement/elements`, REL: 'http://www.sap.com/adt/relations/enhancements', TYPE: 'application/vnd.sap.adt.elementinfo+xml', TITLE: 'Enhancements' });
  }
  const ext = /\bextend\s+behavior\s+for\s+([\w/]+)/i.exec(s);
  if (ext && /^\s*extension\b/i.test(s)) {
    links.push({ HREF: `/sap/bc/adt/bo/behaviordefinitions/${nameToFile(ext[1])}/source/main`, REL: 'http://www.sap.com/adt/relations/navigation', TITLE: 'base_bdef' });
  }
  return links;
}

// ---------------------------------------------------------------------------
// File content normalisation (as abapGit writes it)
// ---------------------------------------------------------------------------

function normaliseSource(type, suffix, text) {
  if (suffix.endsWith('.abap') || suffix === 'abap') {
    let t = text.replace(/\r\n/g, '\n');
    if (t && !t.endsWith('\n')) t += '\n';
    return t;
  }
  if (type === 'DDLS' && suffix === 'asddls' && text && !/[\r\n]$/.test(text)) return text + '\r\n'; // abapGit appends CR LF
  return text;
}

// ---------------------------------------------------------------------------
// deserialize: files -> JSON
// ---------------------------------------------------------------------------

function contextFor(repo, type, name, dir, lv) {
  return { type, name, lang1: repo.lang1, lang2: repo.lang2, lv, dir };
}

function deserializeObject(repo, o, { full = false } = {}) {
  const h = handlerFor(o.type);
  const out = { type: o.type, name: o.name, package: repo.packageOf(o) };
  if (o.type === 'DEVC') {
    out.package = repo.packageOf({ dir: path.dirname(o.dir) });
  }
  const x = repo.values(o);
  const friendly = {};
  if (x) h.extract(x.values, friendly);
  const used = new Set(['xml']);
  const srcs = {};
  for (const [key, suffix] of Object.entries(h.sources)) {
    const f = o.files.get(suffix);
    if (f) { srcs[key] = full ? readText(f) : toLf(readText(f)); used.add(suffix); }
  }
  if (x) {
    // Compare with the template the tool would generate for a new object.
    const lv = repo.siblingLanguageVersion(o.dir, `${o.type}:${o.name}`);
    const ctx = contextFor(repo, o.type, o.name, o.dir, lv);
    Object.assign(out, friendly);
    let patch;
    if (h.generic) patch = clone(x.values);
    else {
      let template = {};
      try { template = h.build(null, { ...friendly, ...srcs }, ctx); } catch { template = {}; }
      patch = diffPatch(template, x.values);
      const rebuilt = writeObjectXml(mergePatch(o.type, '', template, patch), x);
      if (rebuilt !== writeObjectXml(x.values, x)) patch = { '!': 'replace', ...clone(x.values) };
    }
    if (Object.keys(patch).length) out.xml = patch;
    if (x.header !== defaultHeader(o.type)) out.xmlHeader = x.header;
  } else Object.assign(out, friendly);
  Object.assign(out, srcs);
  // remaining files
  for (const [suffix, f] of o.files) {
    if (used.has(suffix)) continue;
    const po = /^i18n\.([a-z0-9_-]+)\.po$/.exec(suffix);
    if (po) { if (full) (out.po ||= {})[po[1]] = readText(f); continue; }
    if (o.type === 'DDLS' && suffix === 'baseinfo') { if (full) out.baseinfo = readText(f); continue; }
    (out.files ||= {})[suffix] = full ? readText(f) : toLf(readText(f));
  }
  return out;
}

function selectObjects(repo, { objects, packages, recursive, all, types }) {
  let list = [];
  if (all) list = [...repo.objects.values()];
  if (packages) {
    for (const p of packages) {
      const dir = repo.pkgDirs.get(p.toUpperCase()) || fail(`package ${p} not found in repo`);
      for (const o of repo.objects.values()) {
        if (o.dir === dir || (recursive && o.dir.startsWith(dir + path.sep))) list.push(o);
      }
    }
  }
  if (objects) {
    for (const spec of objects) {
      const [a, b] = spec.includes(':') ? spec.split(':') : [null, spec];
      const name = b.toUpperCase();
      const hits = a ? [repo.get(a.toUpperCase(), name)].filter(Boolean) : [...repo.objects.values()].filter((o) => o.name === name);
      if (!hits.length) fail(`object ${spec} not found in repo`);
      list.push(...hits);
    }
  }
  if (types) list = list.filter((o) => types.includes(o.type));
  return [...new Set(list)];
}

// ---------------------------------------------------------------------------
// serialize: JSON -> files
// ---------------------------------------------------------------------------

function writeFileIfChanged(file, content, dryRun, log) {
  let buf = contentToBuffer(content);
  if (fs.existsSync(file)) {
    const old = fs.readFileSync(file);
    // keep the line-ending convention of an existing CRLF working-tree file
    if (typeof content === 'string' && !content.includes('\r') && isPureCrlf(old.toString('utf8'))) buf = Buffer.from(content.replace(/\n/g, '\r\n'), 'utf8');
    if (old.equals(buf)) return false;
  }
  if (!dryRun) { fs.mkdirSync(path.dirname(file), { recursive: true }); fs.writeFileSync(file, buf); WRITTEN.add(file); }
  log.push(file);
  return true;
}
const WRITTEN = new Set(); // files touched in this process (selftest bookkeeping)
function deleteFile(file, dryRun, log) {
  if (!fs.existsSync(file)) return false;
  if (!dryRun) fs.unlinkSync(file);
  log.push(file);
  return true;
}

const KNOWN_KEYS = new Set(['type', 'name', 'package', 'description', 'descriptionDe', 'abapLanguageVersion', 'xml', 'xmlHeader',
  'files', 'po', 'baseinfo', 'delete', 'texts', 'sourceType', 'parentPackage', 'programType',
  'labels', 'domain', 'dataType', 'length', 'decimals', 'outputLength', 'lowercase', 'values', 'messages']);

function serializeObject(repo, o, { dryRun = false } = {}) {
  if (!isObj(o)) fail('each object must be a JSON object');
  const type = String(o.type || fail('object without "type"')).toUpperCase();
  const name = String(o.name || fail('object without "name"')).toUpperCase();
  const h = handlerFor(type);
  for (const k of Object.keys(o)) {
    if (!KNOWN_KEYS.has(k) && !(k in h.sources)) fail(`${type} ${name}: unknown key "${k}" (supported: ${[...KNOWN_KEYS, ...Object.keys(h.sources)].join(', ')})`);
  }
  const res = { object: `${type}:${name}`, written: [], deleted: [], warnings: [] };
  let existing = repo.get(type, name);

  if (o.delete) {
    if (!existing) { res.action = 'absent'; return res; }
    for (const f of existing.files.values()) deleteFile(f, dryRun, res.deleted);
    res.action = 'deleted';
    return res;
  }

  // Target folder
  let dir; let prefix;
  if (type === 'DEVC') {
    if (existing) dir = existing.dir;
    else if (name === repo.rootPackage) dir = repo.srcRoot;
    else {
      const parent = String(o.parentPackage || o.package || fail(`DEVC ${name}: "parentPackage" is required for a new package`)).toUpperCase();
      const pdir = repo.pkgDirs.get(parent) || fail(`DEVC ${name}: parent package ${parent} not found in repo`);
      dir = path.join(pdir, repo.folderFor(name, parent));
    }
    prefix = path.join(dir, 'package.devc.');
  } else {
    if (existing) {
      dir = existing.dir;
      const pkg = repo.packageOf(existing);
      if (o.package && o.package.toUpperCase() !== pkg) fail(`${type} ${name} is in package ${pkg}; moving to ${o.package} is not supported`);
    } else {
      const pkg = String(o.package || fail(`${type} ${name}: "package" is required for a new object`)).toUpperCase();
      dir = repo.pkgDirs.get(pkg) || fail(`${type} ${name}: package ${pkg} not found in repo (create it with a DEVC object first)`);
    }
    prefix = path.join(dir, `${nameToFile(name)}.${type.toLowerCase()}.`);
  }
  const fileOf = (suffix) => existing?.files.get(suffix) || prefix + suffix;

  // XML
  const lv = o.abapLanguageVersion ?? repo.siblingLanguageVersion(dir, `${type}:${name}`);
  const ctx = contextFor(repo, type, name, dir, lv);
  const cur = existing ? repo.values(existing) : null;
  if (!cur && h.generic && o.xml === undefined && o.files === undefined) fail(`${type} ${name}: type ${type} is handled generically; a new object needs "xml" and/or "files"`);
  let values = h.build(cur ? cur.values : null, o, ctx);
  if (o.xml !== undefined && !h.generic) {
    if (!isObj(o.xml)) fail(`${type} ${name}: "xml" must be an object`);
    values = mergePatch(type, '', values, o.xml);
  }
  const meta = cur ? { ...cur } : { header: defaultHeader(type) };
  if (o.xmlHeader !== undefined) meta.header = o.xmlHeader;
  const oldDescr = {};
  if (cur) h.extract(cur.values, oldDescr);
  if (cur || Object.keys(values).length) writeFileIfChanged(fileOf('xml'), writeObjectXml(values, meta), dryRun, res.written);

  // Sources
  for (const [key, suffix] of Object.entries(h.sources)) {
    if (!(key in o)) continue;
    const f = fileOf(suffix);
    if (o[key] === null || o[key] === '') deleteFile(f, dryRun, res.deleted);
    else if (typeof o[key] !== 'string') fail(`${type} ${name}: "${key}" must be a string`);
    else writeFileIfChanged(f, normaliseSource(type, suffix, o[key]), dryRun, res.written);
  }

  // DDLS baseinfo
  if (type === 'DDLS') {
    if ('baseinfo' in o) {
      if (o.baseinfo === null || o.baseinfo === '') deleteFile(fileOf('baseinfo'), dryRun, res.deleted);
      else writeFileIfChanged(fileOf('baseinfo'), o.baseinfo, dryRun, res.written);
    } else if (!existing) {
      res.warnings.push('no .baseinfo written: it is produced by activation in the system (abapGit treats it as optional)');
    } else if (o.source !== undefined && existing.files.has('baseinfo') && res.written.some((f) => f.endsWith('.asddls'))) {
      res.warnings.push('kept existing .baseinfo; if data sources/associations changed, it is stale until re-serialized from the system');
    }
  }

  // Translations
  if (o.po !== undefined) {
    if (!isObj(o.po)) fail(`${type} ${name}: "po" must be an object { "de": "<file content>" }`);
    for (const [lang, content] of Object.entries(o.po)) {
      const f = fileOf(`i18n.${lang.toLowerCase()}.po`);
      if (content === null || content === '') deleteFile(f, dryRun, res.deleted);
      else writeFileIfChanged(f, content, dryRun, res.written);
    }
  } else if (h.po && repo.useLxe && repo.i18nLangs.includes('de')) {
    const f = fileOf('i18n.de.po');
    const descr = o.description ?? oldDescr.description;
    if (fs.existsSync(f) && existing) {
      const oldDe = cur?.values && (() => { const t = {}; h.extract(cur.values, t); return t.descriptionDe; })();
      const changed = (o.description !== undefined && o.description !== oldDescr.description)
        || (o.descriptionDe !== undefined && o.descriptionDe !== oldDe);
      if (changed) {
        const po = toLf(fs.readFileSync(f, 'utf8'));
        const upd = poUpdateEntry(po, h.po.refPrefix(name), o.description, o.descriptionDe || undefined);
        if (upd !== null) writeFileIfChanged(f, upd, dryRun, res.written);
        else res.warnings.push(`description entry not found in ${path.basename(f)}; translation file left unchanged`);
      }
    } else if (o.descriptionDe) {
      writeFileIfChanged(f, poWithEntry(h.po.ref(name), descr, o.descriptionDe), dryRun, res.written);
    }
  } else if (existing && o.description !== undefined && o.description !== oldDescr.description && [...existing.files.keys()].some((s) => s.endsWith('.po'))) {
    res.warnings.push('description changed; the .po translation entry still has the old English text (left unchanged)');
  }

  // Additional raw files
  if (o.files !== undefined) {
    if (!isObj(o.files)) fail(`${type} ${name}: "files" must be an object { "<suffix>": "<content>" }`);
    for (const [suffix, content] of Object.entries(o.files)) {
      if (suffix === 'xml' || Object.values(h.sources).includes(suffix)) fail(`${type} ${name}: use the dedicated key instead of files["${suffix}"]`);
      const f = fileOf(suffix);
      if (content === null || content === '') deleteFile(f, dryRun, res.deleted);
      else writeFileIfChanged(f, content, dryRun, res.written);
    }
  }

  res.action = existing ? (res.written.length || res.deleted.length ? 'updated' : 'unchanged') : 'created';
  return res;
}

function serialize(repo, input, opts) {
  const list = Array.isArray(input) ? input : input.objects || (input.type ? [input] : fail('input needs "objects": [...]'));
  // packages first, so objects can be created in them
  const sorted = [...list].sort((a, b) => (String(a.type).toUpperCase() === 'DEVC' ? 0 : 1) - (String(b.type).toUpperCase() === 'DEVC' ? 0 : 1));
  const results = [];
  for (const o of sorted) {
    results.push(serializeObject(repo, o, opts));
    if (!opts.dryRun) repo.scan();
  }
  return results;
}

// ---------------------------------------------------------------------------
// selftest: round trip on a throw-away copy of the repo
// ---------------------------------------------------------------------------

function copyRepo(root) {
  const repo = new Repo(root);
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'abapgit-files-'));
  fs.copyFileSync(path.join(repo.root, '.abapgit.xml'), path.join(tmp, '.abapgit.xml'));
  const rel = path.relative(repo.root, repo.srcRoot);
  fs.cpSync(repo.srcRoot, path.join(tmp, rel), { recursive: true });
  return tmp;
}
function snapshot(dir) {
  const m = new Map();
  const walk = (d) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      const p = path.join(d, e.name);
      if (e.isDirectory()) walk(p); else m.set(path.relative(dir, p), fs.readFileSync(p));
    }
  };
  walk(dir);
  return m;
}
function firstDiff(a, b) {
  if (!a) return 'missing';
  if (!b) return 'unexpected file';
  const la = a.toString('utf8').split('\n'); const lb = b.toString('utf8').split('\n');
  for (let i = 0; i < Math.max(la.length, lb.length); i++) {
    if (la[i] !== lb[i]) return `line ${i + 1}: expected ${JSON.stringify(la[i])} got ${JSON.stringify(lb[i])}`;
  }
  return 'binary difference';
}

function selftest(root, { types, keep = false, verbose = false }) {
  const tmp = copyRepo(root);
  const out = [];
  const log = (s) => out.push(s);
  let failures = 0;
  try {
    const orig = snapshot(tmp);
    const restore = (rel) => fs.writeFileSync(path.join(tmp, rel), orig.get(rel));
    const repo = new Repo(tmp);
    const objs = selectObjects(repo, { all: true, types });
    const stats = {};
    const st = (t) => (stats[t] ||= { objects: 0, update: 0, recreate: 0, lean: 0, friendly: 0, diffs: [] });

    // 1. XML parser round trip on every object XML
    let xmlOk = 0; let xmlBad = 0;
    for (const o of objs) {
      const f = o.files.get('xml');
      if (!f) continue;
      const text = fs.readFileSync(f, 'utf8');
      const x = readObjectXml(text);
      if (writeObjectXml(x.values, x) === toLf(text)) xmlOk++; else { xmlBad++; st(o.type).diffs.push(`${o.name}: XML parser round trip`); }
    }
    log(`XML parse/write: ${xmlOk} identical, ${xmlBad} differing`);

    for (const o of objs) {
      const s = st(o.type); s.objects++;
      const files = [...o.files.values()].map((f) => path.relative(tmp, f));
      const check = (mode) => {
        const bad = [];
        for (const f of files) {
          const abs = path.join(tmp, f);
          const now = fs.existsSync(abs) ? fs.readFileSync(abs) : null;
          if (!now || !(now.equals(orig.get(f)) || (isPureCrlf(orig.get(f).toString("utf8")) && toLf(orig.get(f).toString("utf8")) === now.toString("utf8")))) { bad.push(`${path.basename(f)}: ${firstDiff(orig.get(f), now)}`); restore(f); }
        }
        for (const abs of WRITTEN) {
          const f = path.relative(tmp, abs);
          if (!orig.has(f) && fs.existsSync(abs)) { bad.push(`${path.basename(f)}: ${firstDiff(null, fs.readFileSync(abs))}`); fs.unlinkSync(abs); }
        }
        WRITTEN.clear();
        if (bad.length) { s.diffs.push(`${o.name} [${mode}]: ${bad.join('; ')}`); return false; }
        return true;
      };
      try {
        // a) lean JSON (what an agent sees) applied to the existing object
        const lean = deserializeObject(repo, o);
        if (!lean.xml || Object.keys(lean.xml).length === 0) s.friendly++;
        serializeObject(repo, JSON.parse(JSON.stringify(lean)));
        if (check('lean')) s.lean++;
        // b) full JSON applied to the existing object
        const full = deserializeObject(repo, o, { full: true });
        serializeObject(repo, JSON.parse(JSON.stringify(full)));
        if (check('update')) s.update++;
        // c) delete all files and re-create the object from the full JSON
        for (const f of files) fs.unlinkSync(path.join(tmp, f));
        repo.scan();
        serializeObject(repo, JSON.parse(JSON.stringify(full)));
        if (check('recreate')) s.recreate++;
      } catch (e) {
        s.diffs.push(`${o.name}: ERROR ${e.message}`);
        for (const f of files) restore(f);
        for (const abs of WRITTEN) if (!orig.has(path.relative(tmp, abs)) && fs.existsSync(abs)) fs.unlinkSync(abs);
        WRITTEN.clear();
      }
      repo.scan();
    }

    log('');
    log('type  objects  lean-update  full-update  recreate  no-xml-patch');
    for (const [t, s] of Object.entries(stats).sort()) {
      log(`${t.padEnd(5)} ${String(s.objects).padStart(7)} ${String(s.lean).padStart(12)} ${String(s.update).padStart(12)} ${String(s.recreate).padStart(9)} ${String(s.friendly).padStart(13)}`);
      if (s.lean !== s.objects || s.update !== s.objects || s.recreate !== s.objects) failures++;
    }
    const diffs = Object.entries(stats).flatMap(([t, s]) => s.diffs.map((d) => `${t} ${d}`));
    if (diffs.length) {
      log('');
      log('Differences:');
      for (const d of verbose ? diffs : diffs.slice(0, 60)) log(`  ${d}`);
      if (!verbose && diffs.length > 60) log(`  ... ${diffs.length - 60} more (--verbose)`);
    }

    // 2. create new objects from minimal JSON
    const pkg = [...repo.pkgDirs.keys()].find((p) => p !== repo.rootPackage && [...repo.objects.values()].some((x) => x.type === 'CLAS' && repo.packageOf(x) === p));
    if (pkg) {
      const res = serialize(repo, { objects: [
        { type: 'CLAS', name: 'ZCL_AGF_SELFTEST', package: pkg, description: 'abapgit-files self test', descriptionDe: 'abapgit-files Selbsttest',
          source: 'CLASS zcl_agf_selftest DEFINITION PUBLIC FINAL CREATE PUBLIC.\n  PUBLIC SECTION.\n    METHODS hello RETURNING VALUE(result) TYPE string.\nENDCLASS.\n\nCLASS zcl_agf_selftest IMPLEMENTATION.\n  METHOD hello.\n    result = `Hello`.\n  ENDMETHOD.\nENDCLASS.',
          testclasses: 'CLASS ltc_test DEFINITION FINAL FOR TESTING DURATION SHORT RISK LEVEL HARMLESS.\n  PRIVATE SECTION.\n    METHODS hello FOR TESTING.\nENDCLASS.\n\nCLASS ltc_test IMPLEMENTATION.\n  METHOD hello.\n    cl_abap_unit_assert=>assert_equals( exp = `Hello` act = NEW zcl_agf_selftest( )->hello( ) ).\n  ENDMETHOD.\nENDCLASS.' },
        { type: 'DDLS', name: 'ZI_AGF_SELFTEST', package: pkg, description: 'abapgit-files self test',
          source: "@AccessControl.authorizationCheck: #NOT_REQUIRED\n@EndUserText.label: 'abapgit-files self test'\ndefine view entity ZI_AGF_SelfTest\n  as select from I_Language\n{\n  key Language\n}" },
      ] }, {});
      log('');
      log(`New objects in package ${pkg}:`);
      for (const r of res) {
        for (const f of r.written) {
          log(`--- ${path.relative(tmp, f)}`);
          log(fs.readFileSync(f, 'utf8').replace(/\r/g, '\\r'));
        }
        for (const w of r.warnings) log(`(warning ${r.object}: ${w})`);
      }
    }
  } finally {
    if (!keep) fs.rmSync(tmp, { recursive: true, force: true });
    else out.push(`\n(kept copy: ${tmp})`);
  }
  return { text: out.join('\n'), failures };
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

function parseArgs(argv) {
  const pos = []; const opt = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const k = a.slice(2);
      if (['dry-run', 'full', 'keep', 'recursive', 'all', 'compact', 'verbose'].includes(k)) opt[k] = true;
      else opt[k] = argv[++i];
    } else pos.push(a);
  }
  return { pos, opt };
}
const list = (s) => (s ? s.split(',').map((x) => x.trim()).filter(Boolean) : undefined);

const USAGE = `abapgit-files - JSON <-> abapGit files

  node abapgit-files.mjs serialize   <input.json | -> --repo <repo root> [--dry-run] [--root-package PKG]
  node abapgit-files.mjs deserialize <repo root> (--objects TYPE:NAME,... | --package PKG [--recursive] | --all)
                                     [--types CLAS,DDLS] [--full] [--compact]
  node abapgit-files.mjs selftest    <repo root> [--types CLAS,DDLS] [--keep] [--verbose]

Input on stdin: use "-" (or omit the file) for serialize.`;

async function readStdin() {
  const chunks = [];
  for await (const c of process.stdin) chunks.push(c);
  return Buffer.concat(chunks).toString('utf8');
}

async function main() {
  const [cmd, ...rest] = process.argv.slice(2);
  const { pos, opt } = parseArgs(rest);
  if (!cmd || cmd === 'help' || cmd === '--help') { console.log(USAGE); return 0; }
  if (cmd === 'serialize') {
    const repoRoot = opt.repo || fail('--repo <repo root> is required');
    const text = !pos[0] || pos[0] === '-' ? await readStdin() : fs.readFileSync(pos[0], 'utf8');
    let input;
    try { input = JSON.parse(text.replace(/^﻿/, '')); } catch (e) { fail(`invalid JSON input: ${e.message}`); }
    const repo = new Repo(repoRoot, { rootPackage: opt['root-package'] || input.rootPackage });
    const results = serialize(repo, input, { dryRun: !!opt['dry-run'] });
    const rel = (f) => path.relative(repo.root, f).replace(/\\/g, '/');
    console.log(JSON.stringify(results.map((r) => ({
      object: r.object, action: r.action,
      ...(r.written.length ? { written: r.written.map(rel) } : {}),
      ...(r.deleted.length ? { deleted: r.deleted.map(rel) } : {}),
      ...(r.warnings.length ? { warnings: r.warnings } : {}),
    })), null, 1));
    return 0;
  }
  if (cmd === 'deserialize') {
    const repo = new Repo(pos[0] || opt.repo || fail('repo root is required'), { rootPackage: opt['root-package'] });
    const objs = selectObjects(repo, {
      objects: list(opt.objects), packages: list(opt.package), recursive: !!opt.recursive, all: !!opt.all, types: list(opt.types)?.map((t) => t.toUpperCase()),
    });
    if (!objs.length) fail('no objects selected (use --objects, --package or --all)');
    const result = { objects: objs.map((o) => deserializeObject(repo, o, { full: !!opt.full })) };
    process.stdout.write(JSON.stringify(result, null, opt.compact ? 0 : 1) + '\n');
    return 0;
  }
  if (cmd === 'selftest') {
    const r = selftest(pos[0] || opt.repo || fail('repo root is required'), { types: list(opt.types)?.map((t) => t.toUpperCase()), keep: !!opt.keep, verbose: !!opt.verbose });
    console.log(r.text);
    console.log(r.failures ? `\nSELFTEST: ${r.failures} type(s) with differences` : '\nSELFTEST: OK');
    return r.failures ? 1 : 0;
  }
  fail(`unknown command "${cmd}"\n\n${USAGE}`);
}

main().then((rc) => { process.exitCode = rc; }).catch((e) => {
  if (e instanceof UserError) { console.error(`error: ${e.message}`); process.exitCode = 2; } else { console.error(e); process.exitCode = 3; }
});
