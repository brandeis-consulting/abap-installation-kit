# abapgit-files

Small, deterministic command-line tool that converts a simple JSON description of
ABAP objects into abapGit-format files in a local git checkout - and back.

Purpose: an agent (or a human) developing ABAP "off-stack" - edit files locally,
push to GitHub, let the systems pull via abapGit - only needs to know ABAP/CDS
syntax and a trivial JSON shape, not the abapGit XML and file-name conventions.

- Plain Node.js (>= 18, ES module), zero npm dependencies, one file.
- Reads `.abapgit.xml` (`STARTING_FOLDER`, `FOLDER_LOGIC` `FULL`/`PREFIX`,
  `MASTER_LANGUAGE`, `I18N_LANGUAGES`, `USE_LXE`) to find the folder of a package.
- Existing objects: only what the JSON says is changed; every other XML field,
  translation (`.po`) and `.baseinfo` file stays byte-identical.
- New objects: XML is generated with the values abapGit would write; the ABAP
  language version is derived deterministically from the package (see
  [ABAP language version](#abap-language-version)) - never guessed.
- Line endings: LF as abapGit writes them. If a working-tree file is CRLF
  (`core.autocrlf`), the tool keeps CRLF for that file.

## Usage

```sh
# JSON -> files (input file or stdin with "-")
node abapgit-files.mjs serialize changes.json --repo ../abap-prc
node abapgit-files.mjs serialize - --repo ../abap-prc < changes.json
node abapgit-files.mjs serialize changes.json --repo ../abap-prc --dry-run

# files -> JSON
node abapgit-files.mjs deserialize ../abap-prc --objects CLAS:ZCL_X,DDLS:ZI_X > out.json
node abapgit-files.mjs deserialize ../abap-prc --objects ZCL_X            # any type
node abapgit-files.mjs deserialize ../abap-prc --package ZABAP_PRC_RUN_APP [--recursive]
node abapgit-files.mjs deserialize ../abap-prc --all --types CLAS,INTF --compact
#   --full : also emit .po translations and DDLS .baseinfo (needed to re-create
#            an object byte-identically; not needed for normal editing)

# round-trip self test on a throw-away copy of the repo (never touches the repo)
node abapgit-files.mjs selftest ../abap-prc [--types CLAS,DDLS] [--verbose] [--keep]

# all commands: --descriptor <file> = installation descriptor of the entry repository
# (default <repo>/installer/installation-descriptor.json, optional)
node abapgit-files.mjs serialize changes.json --repo ../abap-prc-demo --descriptor ../abap-prc/installer/installation-descriptor.json
```

`serialize` prints what it did per object (`created` / `updated` / `unchanged` /
`deleted`, files written, warnings). Exit code 0 = ok, 2 = input error (message on
stderr), 3 = internal error. `selftest` exits 1 if any object differs.

Typical agent loop: `deserialize` the objects to change, edit `source` (and
`description` etc.) in the JSON, `serialize` it back, check `git diff`, run
abaplint, commit.

## MCP server

`mcp-server.mjs` exposes the same logic as a local MCP server (stdio, zero
dependencies, imports `abapgit-files.mjs`). An agent then writes a whole set of
objects in one tool call instead of shelling out to the CLI with JSON files.

| Tool | Input | Result |
|------|-------|--------|
| `info` | `repo` | layout: which package the starting folder is, each package with folder, parent, language version and object count, and descriptor packages not yet in the repo. Saves the agent from listing files. |
| `write_objects` | `repo`, `objects` (per-object JSON as below), optional `packages` (`[{name, description, parent}]`, created first), optional `package` (default package of new objects without one; else the only new package of the call), optional `commit` (commit message) | `OK: ...` or `ERRORS: ...`, then one line per object (`created`/`updated`/`unchanged`/`deleted`, files, `WARN:`). A failing object does not stop the others; its line says what to fix. Then the reference check of the written objects (as `check`). With `commit`: the written folders are committed and pushed in the same call, only if there is no error and no check problem. `edits` (`[{old, new, key?}]`) instead of `source` changes an existing object by replacement: each `old` must occur exactly once (`key` selects another source part such as `localsImp`). New objects with a source take `description` from `@EndUserText.label` if it is omitted. Enum values ignore case, blanks, `_` and `-`; unambiguous synonyms of a key (`extensible`, `version`, `binding`, `columns`, `ddlSource`) are read as the real key with a `WARN`, other unknown keys get a "did you mean" hint. |
| `read_objects` | `repo`, `objects` (`["TYPE:NAME", "NAME"]`) | compact JSON as `deserialize`, to edit and write back; tables come as table DDL in `source` (as in ADT), so `edits` can change single lines. `write_objects` accepts a TABL either as `source` (table DDL: `@EndUserText.label`, `@AbapCatalog.enhancement.category`/`deliveryClass`/`dataMaintenance`, `define table|structure`, `[key] name : type [not null];`, `include`, `@Semantics.amount.currencyCode`/`quantity.unitOfMeasure` for references) or as `fields`. |
| `check` | `repo`, optional `package` (with sub-packages) | local check without SAP: names referenced in CDS (`select from`, `join`, `projection on`, `composition of`, `association to`, `redirected to`), BDEF (`define behavior for`, `persistent table`, `draft table`, `implementation in class`), SRVD (`expose`), DDLX, DCLS, SRVB and behavior pools exist in the repo; names not starting with Z/Y count as SAP objects; names found in another abapGit clone next to the repo are reported as info. Also: declared name = file name (DDLS, CLAS, INTF, SRVD, BDEF), XML parses. Runs the `abaplint` CLI in addition if it is installed. |
| `commit_push` | `repo`, `message`, optional `paths` (default: starting folder and `installer/`) | `OK <hash> pushed to <branch>` or the git error. Pushes the current branch, never forces. |

`repo` may be a Windows, POSIX or Git Bash path (`/c/...`, `/tmp/...`) and may point to a folder inside the repo: the server walks up to `.abapgit.xml`.

Registration in a project `.mcp.json`:

```json
{
  "mcpServers": {
    "abapgit-files": {
      "command": "node",
      "args": ["C:/path/to/abap-installation-kit/tools/abapgit-files/mcp-server.mjs"]
    }
  }
}
```

The tool schemas are kept small on purpose (about 2 300 characters for all five):
they are part of the agent's context on every call. The per-type keys are listed
in this README; error messages name the wrong key or missing value.

On `initialize` the server sends short instructions (workflow `info` ->
`write_objects` with `commit`; `check` and `commit_push` remain for separate use).
Every tool call is a model turn that re-reads the whole context, so fewer calls
save more than shorter results. `bindingType` of SRVB also accepts
spellings such as `ODATA_V4_UI` or `OData V4 - UI`.

Folder logic `FULL`: the package of the starting folder is the repository package
of the installation descriptor (`repositories[].package` of the entry whose `url`
is the clone's `origin`, or of the only entry), as abapGit maps it. Without such
an entry it is taken from the descriptor where unambiguous (parent of the
descriptor packages that are first-level folders), so a new first-level package
can name its real parent.

Smoke test (temporary repo in the OS temp folder, also tests `commit_push`
against a local bare remote): `node mcp-smoke.mjs [--keep]`.

## JSON shape

```json
{
  "objects": [
    {
      "type": "CLAS",
      "name": "ZCL_PRC_EXAMPLE",
      "package": "ZABAP_PRC_RUN_APP",
      "description": "Example class",
      "descriptionDe": "Beispielklasse",
      "source": "CLASS zcl_prc_example DEFINITION PUBLIC FINAL CREATE PUBLIC.\n  PUBLIC SECTION.\nENDCLASS.\n\nCLASS zcl_prc_example IMPLEMENTATION.\nENDCLASS.",
      "testclasses": "CLASS ltc_test DEFINITION FINAL FOR TESTING DURATION SHORT RISK LEVEL HARMLESS.\n ...",
      "localsImp": "..."
    },
    {
      "type": "DDLS",
      "name": "ZI_PRC_EXAMPLE",
      "package": "ZABAP_PRC_RUN_APP",
      "description": "Example view",
      "source": "@AccessControl.authorizationCheck: #NOT_REQUIRED\n@EndUserText.label: 'Example view'\ndefine view entity ZI_PRC_Example\n  as select from zprc_run\n{\n  key uuid as UUID\n}"
    }
  ]
}
```

A bare array or a single object is accepted as well. Rules:

- `type`, `name`: required. Names are case-insensitive (stored upper case).
- `package`: required for new objects, ignored (but checked) for existing ones.
  Moving objects between packages is not supported.
  **For a `DEVC` object, `package` is the parent package** (same as
  `parentPackage`). If omitted, the parent listed for the package in the
  installation descriptor is used; otherwise it is an error.
- A key that is **omitted** keeps the existing value; for a new object the default
  is used. `null` or `""` on a source key deletes that file (e.g.
  `"testclasses": null`).
- `"delete": true` removes all files of the object.
- `abapLanguageVersion`: `"cloud"`, `"standard"` (aliases `"abapCloud"`,
  `"standardAbap"`) or a raw value (`"5"`, `"X"`, ...). Normally **omit it**: new
  objects get the package's language version (next section). Can also be set once
  at the top level of the input (`{ "abapLanguageVersion": "cloud", "objects": [...] }`).
  A value that contradicts the package gives a warning.
- `xml`: merge patch onto the object's XML values (the content of `<asx:values>`
  as JSON, see below). Use it for any field without a dedicated key. Objects
  merge recursively, everything else replaces, `null` removes a field; new
  fields are inserted at the position abapGit uses. `"!": "replace"` inside an
  object replaces it completely.
- `files`: additional raw files by suffix, e.g. `{ "json": "..." }` for
  `zx.sajc.json`. Binary content: `{ "base64": "..." }`.
- `po`: `{ "de": "<complete .po file>" }` (written verbatim). Normally omitted -
  existing translation files are kept.
- `baseinfo` (DDLS): complete `.baseinfo` file content. Normally omitted.

### Keys per type

| Type | Source keys (file) | Other keys | Generated for new objects |
|------|--------------------|------------|---------------------------|
| CLAS | `source` (.clas.abap), `testclasses`, `localsDef`, `localsImp`, `macros` | `description`, `descriptionDe` | `CATEGORY` from the class definition (`FOR TESTING` 05 + duration/risk, `FOR BEHAVIOR OF` 06 + `CLSDEFINT`, `FOR EVENTS OF` 07, `INHERITING FROM cx_*` 40); `WITH_UNIT_TESTS` from `testclasses` |
| INTF | `source` (.intf.abap) | `description`, `descriptionDe` | |
| PROG | `source` (.prog.abap) | `description` (report title), `texts` (`[["I","001","Text"],["S","P_TEST","Test mode"]]`, optional 4th element = length), `programType` (`"1"`, `"I"`) | text pool lengths |
| DDLS | `source` (.ddls.asddls) | `description`, `sourceType` | `SOURCE_TYPE` from the source (W view entity, P projection, V classic view, A abstract, Q custom, F table function, H hierarchy) |
| DCLS | `source` (.dcls.asdcls) | `description` | |
| BDEF | `source` (.bdef.asbdef) | `description` | ADT `LINKS` (versions, source, enhancements if `extensible`, `base_bdef` for extensions, language-version link for standard ABAP) |
| DDLX | `source` (.ddlx.asddlxs) | `description` | |
| SRVD | `source` (.srvd.srvdsrv) | `description` | |
| DTEL | - | `description`, `domain` or `dataType` + `length` [+ `decimals`], `labels` (`short`, `medium`, `long`, `heading`) | label lengths 10/20/40/55 |
| DOMA | - | `description`, `dataType`, `length`, `decimals`, `outputLength`, `lowercase`, `values` (`[["ST","Started"], ...]`) | |
| MSAG | - | `description`, `messages` (`{"001": "Text &1"}`) | |
| DEVC | - | `description`, `package` = `parentPackage` (new; default from the descriptor) | folder per folder logic |
| TABL | - | `description`, `fields`, `tableCategory`, `deliveryClass`, `dataMaintenance`, `enhancementCategory`, `dataClass`, `authorizationGroup` | see [TABL](#tabl) |
| SRVB | - | `description`, `serviceDefinition`, `bindingType`, `serviceVersion`, `published` | see [SRVB](#srvb) |
| any other | - | `xml`, `files`; `description` for SUSO | nothing - give the full `xml` |

`descriptionDe` (CLAS, INTF, DDLS) writes the German description into the XML and the
`.po` file (only when the repo uses LXE translations with `DE`). When the English
`description` of a CLAS/INTF/DDLS changes, the `msgid` of its `.po` entry is updated
as well. For other types the `.po` file is left unchanged (warning).

### ABAP language version

Agents must not guess it: standard ABAP (`X`) in an ABAP Cloud software component
makes abapGit reject the object. When neither the object nor the top level of the
input sets `abapLanguageVersion`, a new object gets, in this order:

1. the language version in the package's own `package.devc.xml`, if it has one;
2. the installation descriptor (`installer/installation-descriptor.json`, or
   `--descriptor`): `packages[].languageVersion` of the package or of its nearest
   listed ancestor (`abapCloud` = cloud, anything else = standard). The descriptor
   lists only packages that differ from their parent, so a sub-package inherits;
3. the existing objects in the same package folder (majority; a tie is an error);
4. otherwise the tool stops with an error asking for an explicit value.

The value is applied to every type that stores one: CLAS, INTF, DDLS, DCLS, DDLX,
SRVD, BDEF, DTEL, DOMA, TABL (`DD02V` and `TABL_EXTRAS`), SRVB. Exception: PROG is
always standard unless set explicitly (executable programs do not exist in ABAP
Cloud). Existing objects keep their value unless the JSON sets one. `deserialize`
emits `abapLanguageVersion` only for objects that differ from what the package
would give.

### TABL

```json
{ "type": "TABL", "name": "ZPRB_WFRQ", "package": "ZABAP_PRC_PENDING_WORKFLOW",
  "description": "Approval request",
  "fields": [
    { "name": "client", "key": true, "type": "abap.clnt" },
    { "name": "request_uuid", "key": true, "type": "sysuuid_x16" },
    { "name": "note", "type": "abap.char(80)" },
    { "name": "amount", "type": "abap.curr(15,2)", "reference": "currency" },
    { "name": "currency", "type": "abap.cuky" },
    { "name": "last_changed_at", "type": "abp_lastchange_tstmpl" },
    { "include": "sych_bdl_draft_admin_inc", "group": "%admin" } ] }
```

- `fields[]`: `name`, `key` (default false), `notNull` (default = `key`), `type`
  = data element or built-in `abap.<type>[(len[,dec])]`: char, numc, clnt, cuky,
  unit, lang, dats, tims, int1, int2, int4, int8, dec, curr, quan, raw, string,
  rawstring, fltp (checked against existing files: char numc clnt cuky unit int1
  int4 int8 dec curr quan rawstring). `reference` (curr/quan only, required):
  `"FIELD"` or `"TABLE.FIELD"`. Include: `include`, optional `group`, `name`
  (default `.INCLUDE`). Order = order in the table.
- Table: `tableCategory` `transparent` (default) / `structure`; `deliveryClass`
  (default `A`); `dataClass` (default `APPL0`); `dataMaintenance` `restricted`
  (default) / `allowed` / `notAllowed` / `display`; `enhancementCategory`
  `notExtensible` (default) / `characterLike` / `characterLikeOrNumeric` / `any` /
  `notClassified`; `authorizationGroup` (`TABL_EXTRAS/TDDAT`). Client dependency
  (`CLIDEP`) follows from a first field of type `clnt`/`MANDT`.
- Values the system derives are generated where known: `VALEXI`/`SHLPORIGIN` for
  data elements whose domain in the repo has fixed values (and `ABAP_BOOLEAN`,
  `DEVCLASS`, `TROBJTYPE`), the text of `SYCH_BDL_DRAFT_ADMIN_INC`. Others (e.g.
  `LANGDEP`) come from the system - check `git diff` after the first abapGit
  serialization. When `fields` are changed on an existing table, these values are
  kept for fields whose type did not change.
- Fallback: a new table without `fields` needs the complete `xml` (XML as JSON,
  below).

### SRVB

```json
{ "type": "SRVB", "name": "ZUI_PRB_WF_APPR_O4", "package": "ZABAP_PRC_PENDING_WORKFLOW",
  "description": "Approval Requests", "serviceDefinition": "ZUI_PRB_WF_APPR_O4" }
```

- `bindingType`: `odataV4Ui` (default), `odataV4WebApi`, `odataV2Ui`,
  `odataV2WebApi` (Web API = `BIND_TYPE_CATEGORY` 1; V2 not checked against
  real files). `serviceVersion`: default 1 (`0001`). Service name = binding name.
- `published`: default **true**. abapGit publishes the service group on pull only
  if `PUBLISHED` is `true` (checked in `ZCL_ABAPGIT_OBJECT_SRVB`, method `publish`);
  all existing SRVB files in the ABAP-PRC repos have `true`, and the benchmark
  runs confirmed "SRVB published by the pull". Set `false` only for a binding that
  must stay unpublished (writes `ALLOWED_ACTION` `PUBLISH`, not checked against a
  real file).
- Fallback: a new binding without `serviceDefinition` needs the complete `xml`.

### XML as JSON

The `xml` key mirrors the abapGit XML below `<asx:values>`:

| XML | JSON |
|-----|------|
| `<TAG>text</TAG>` | `"TAG": "text"` |
| element with `<item>` children | array |
| element with unique child tags | object |
| element with one repeated child tag `T` | `{ "T[]": [ ... ] }` |

Example - raw form of a transparent table (fallback; normally use `fields`):

```json
{ "type": "TABL", "name": "ZPRC_EXAMPLE", "package": "ZABAP_PRC_RUN_APP", "xml": {
  "DD02V": { "TABNAME": "ZPRC_EXAMPLE", "DDLANGUAGE": "E", "TABCLASS": "TRANSP", "CLIDEP": "X",
             "DDTEXT": "Example", "MASTERLANG": "E", "CONTFLAG": "A", "EXCLASS": "1", "ABAP_LANGUAGE_VERSION": "5" },
  "DD09L": { "TABNAME": "ZPRC_EXAMPLE", "AS4LOCAL": "A", "TABKAT": "0", "TABART": "APPL0", "BUFALLOW": "N" },
  "DD03P_TABLE": { "DD03P[]": [
    { "FIELDNAME": "CLIENT", "KEYFLAG": "X", "ADMINFIELD": "0", "INTTYPE": "C", "INTLEN": "000006", "NOTNULL": "X", "DATATYPE": "CLNT", "LENG": "000003", "MASK": "  CLNT" },
    { "FIELDNAME": "UUID", "KEYFLAG": "X", "ROLLNAME": "SYSUUID_X16", "ADMINFIELD": "0", "NOTNULL": "X", "COMPTYPE": "E" } ] },
  "TABL_EXTRAS": { "ABAP_LANGUAGE_VERSION": "5" } } }
```

`deserialize` emits `xml` only for what the generated default does not already
produce, so for most objects the JSON contains just the friendly keys and the
sources.

## Self test

`selftest <repo>` copies `.abapgit.xml` and the starting folder to a temp folder and
checks every object of every type:

1. XML parser: parse and re-write every object XML - byte-identical.
2. `lean-update`: default `deserialize` output serialized onto the existing object.
3. `full-update`: `deserialize --full` output serialized onto the existing object.
4. `recreate`: all files of the object deleted, object re-created from the
   `--full` JSON (exercises the new-object templates).
5. Creates a new CLAS (with test class and German description) and a new DDLS
   and prints the files.
6. Language version and new types (`ok` / `FAIL` per check): test packages in the
   copy with descriptor entries `abapCloud` / `standardAbap`, a `package.devc.xml`
   with a language version, a package without any information (must fail, then
   derive from an object in the folder), top-level value and contradiction warning,
   DEVC parent from the descriptor or error; TABL (client, data element, char,
   curr + reference, cuky, `ABAP_BOOLEAN`, string, draft include) and SRVB (V4 UI,
   Web API unpublished) from friendly JSON in a cloud and a standard package, each
   deserialized without `xml` and re-created byte-identically. `--verbose` prints
   the generated TABL and SRVB XML.

Covered repos (all `SELFTEST: OK`): abap-prc, abap-prc-demo, abap-prc-test,
abap-prc-tools, abap-dev-benchmark.

## Lint

`SAPLint` (ARC-1) checks one source at a time, so references to other objects of
the change (table in a view, view in a BDEF, class in a BDEF) show up as "not
found". Treat those as expected, check the rest per file, and do the cross-object
check on the whole package folder together: abaplint CLI with an `abaplint.json`
whose `files` covers the package folder (`/src/<package folder>/**/*.*`), or simply
the activation after the installer pull, which is the real check.

A file counts as identical if it is byte-identical, or if the working-tree file
is CRLF and the result is the same content in LF (git stores LF).
`no-xml-patch` counts objects whose XML is fully explained by the friendly keys.

## Known limits

- `.baseinfo` (DDLS) is not generated. abapGit writes it from the activated view
  (`BASEINFO_STRING`: data sources, associations, base view) and treats a missing
  file as fine on pull. It is kept for existing objects; after a change of data
  sources or associations it is stale until the object is serialized again from
  the system.
- `.po` files are not generated except the description entry of CLAS/INTF/DDLS;
  annotation texts, text symbols etc. come from the system after translation.
- SICF, WAPA, FUGR, ... are handled generically (round trip exact, but new
  objects need the full `xml`).
- Function groups, class method descriptions (`DESCRIPTIONS`), class text pools
  and exception-class texts (`SOTR`) have no friendly keys - use `xml`.
- Labels of DTEL, `SOURCE_TYPE` of DDLS, BDEF `LINKS` etc. are derived the way the
  system usually sets them; the system may still store a different value (e.g.
  a DDLS that was turned into a projection keeps `SOURCE_TYPE` `W`). Check
  `git diff` after abapGit serialized the object from the system once.
- Folder logic `MIXED` is not supported. The root package name is inferred from
  the first-level folders (`FULL`) or must be given with `--root-package`.
