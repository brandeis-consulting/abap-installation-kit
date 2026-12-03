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
  language version is taken from nearby objects (same package, else the package
  subtree around it).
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
```

`serialize` prints what it did per object (`created` / `updated` / `unchanged` /
`deleted`, files written, warnings). Exit code 0 = ok, 2 = input error (message on
stderr), 3 = internal error. `selftest` exits 1 if any object differs.

Typical agent loop: `deserialize` the objects to change, edit `source` (and
`description` etc.) in the JSON, `serialize` it back, check `git diff`, run
abaplint, commit.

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
- A key that is **omitted** keeps the existing value; for a new object the default
  is used. `null` or `""` on a source key deletes that file (e.g.
  `"testclasses": null`).
- `"delete": true` removes all files of the object.
- `abapLanguageVersion`: `"cloud"`, `"standard"` or a raw value (`"5"`, `"X"`, ...).
  Default for new objects: majority of nearby objects (PROG: always standard).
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
| DEVC | - | `description`, `parentPackage` (new) | folder per folder logic |
| any other | - | `xml`, `files`; `description` for TABL, SRVB, SUSO | nothing - give the full `xml` |

`descriptionDe` (CLAS, INTF, DDLS) writes the German description into the XML and the
`.po` file (only when the repo uses LXE translations with `DE`). When the English
`description` of a CLAS/INTF/DDLS changes, the `msgid` of its `.po` entry is updated
as well. For other types the `.po` file is left unchanged (warning).

### XML as JSON

The `xml` key mirrors the abapGit XML below `<asx:values>`:

| XML | JSON |
|-----|------|
| `<TAG>text</TAG>` | `"TAG": "text"` |
| element with `<item>` children | array |
| element with unique child tags | object |
| element with one repeated child tag `T` | `{ "T[]": [ ... ] }` |

Example - a transparent table (generic type, full XML needed for a new object):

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
- TABL, SRVB, SICF, WAPA, FUGR, ... are handled generically (round trip exact,
  but new objects need the full `xml`).
- Function groups, class method descriptions (`DESCRIPTIONS`), class text pools
  and exception-class texts (`SOTR`) have no friendly keys - use `xml`.
- Labels of DTEL, `SOURCE_TYPE` of DDLS, BDEF `LINKS` etc. are derived the way the
  system usually sets them; the system may still store a different value (e.g.
  a DDLS that was turned into a projection keeps `SOURCE_TYPE` `W`). Check
  `git diff` after abapGit serialized the object from the system once.
- Folder logic `MIXED` is not supported. The root package name is inferred from
  the first-level folders (`FULL`) or must be given with `--root-package`.
