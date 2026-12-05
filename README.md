# ABAP Installation Kit

Installs, updates, repairs and uninstalls a set of abapGit repositories – at the push of a button, with a test run
first and every change recorded in your transport request. It also creates what abapGit cannot deliver: launchpad
catalogs and apps, SU24 default values.

Used by the [ABAP Processing Center](https://github.com/brandeis-consulting/abap-prc); usable for any project that
follows the [installation descriptor](#installation-descriptor) below.

## Contents

| Path | What |
| --- | --- |
| [`installer/zaik_install_and_repair.abap`](installer/zaik_install_and_repair.abap) | The installer: one report, no DDIC objects, no text pool. Paste it into `$TMP` and run it. Not an abapGit object, so an uninstall never deletes it. |
| [`src/`](src/) | The kit's tools in abapGit format. The installer pulls them into the local package `$ZAIK` (below `$TMP`, not transported) before every run (step `KIT_UPDATE`). |
| [`src/zaik_app_deployer.prog.abap`](src/zaik_app_deployer.prog.abap) | The [app deployer](#app-deployer) `ZAIK_APP_DEPLOYER`: a stand-alone tool that deploys one Fiori app to the launchpad in three steps – Developer (catalog, launchpad app, SU24 values), Basis (role, business catalog), My user (role assignment). The installer calls it for every app. |
| `src/zaik_run.tabl.xml`, `src/zaik_run_item.tabl.xml` | The [run log](#run-log) `ZAIK_RUN` (one row per run) and `ZAIK_RUN_ITEM` (one row per finding). |

## Install the kit

Requirements: an on-premise or private cloud ABAP system (tested on S/4HANA 2023 and 2025) with the [abapGit developer version](https://docs.abapgit.org/user-guide/getting-started/install.html)
(report `ZABAPGIT`, the kit calls its API).

### abapGit developer version

The kit needs the developer version (report `ZABAPGIT` plus the classes `ZCL_ABAPGIT_*`), not only the standalone
report `ZABAPGIT_STANDALONE`: it calls abapGit's classes. Without them it stops with `REPO_ERROR` ("abapGit
developer version missing"). Once per system, local objects only, nothing transported:

1. **SSL (STRUST):** the system must reach `github.com`, `codeload.github.com` and `raw.githubusercontent.com`
   over HTTPS. Import the root certificate of their chain (shown in the browser) into **SSL client Anonymous**
   (`ANONYM`) and **SSL client Standard** (`DFAULT`), save. Behind a proxy: maintain it in abapGit's settings.
2. **Standalone version:** SE38 – create report `ZABAPGIT_STANDALONE` in `$TMP`, paste
   [`zabapgit_standalone.prog.abap`](https://raw.githubusercontent.com/abapGit/build/main/zabapgit_standalone.prog.abap),
   activate.
3. **Developer version:** run `ZABAPGIT_STANDALONE` – *New Online* – URL `https://github.com/abapGit/abapGit`,
   new local package `$ZABAPGIT`, branch `main` – *Clone online repo*, then *Pull*. Activate everything that stays
   inactive (ADT: Activate Inactive Objects). Result: report `ZABAPGIT` and the classes in `$ZABAPGIT`.
4. **Update later:** run `ZABAPGIT` (or the standalone version), open the repository `$ZABAPGIT`, *Pull*.

The standalone report can stay; the kit uses only the developer version. Details:
[abapGit installation](https://docs.abapgit.org/user-guide/getting-started/install.html).

### The kit

1. SE38 (or ADT): create report `ZAIK_INSTALL_AND_REPAIR` in `$TMP`.
2. Paste [`installer/zaik_install_and_repair.abap`](installer/zaik_install_and_repair.abap), activate.
3. Run it. Every field has F1 help. Nothing else is needed: before every run the kit creates the local package
   `$ZAIK` (below `$TMP`, software component `LOCAL`, never transported), registers it in abapGit with this
   repository and pulls [`src/`](src/) into it (step `KIT_UPDATE`): app deployer, run log.
   The installed projects do not depend on these tools. If an earlier kit version installed the package `ZAIK`
   (contract of the former BAdI deployment descriptors), the kit offers to delete it (critical step
   `UNINST_AIK`, hint `KIT_WAITING` until then) – only a hint while objects outside `ZAIK` still use it.

**Update the kit:** the kit compares itself with
[`installer/zaik_install_and_repair.abap`](installer/zaik_install_and_repair.abap) on GitHub. If they differ, it
stops with `KIT_OUTDATED`. The step (safe, runs in a real run) checks the syntax of the GitHub version, writes
it over the report and stops the run – start the report again. Without the step: paste the new version over
the old one, activate, start again. `P_KITCHK = space` switches the comparison off.

## Use it – example ABAP Processing Center

The screen has three blocks, top to bottom: **Project**, **Mode**, **Execution**. Nothing else – all other
settings come from the installation descriptor (and can be passed with `SUBMIT`, see below).

1. Start `ZAIK_INSTALL_AND_REPAIR`.
2. **Project – Entry repository (GitHub):** `https://github.com/brandeis-consulting/abap-prc` (the default),
   then **Load** (or Enter). The kit reads the installation descriptor from there and shows one check box per
   repository below it (required ones are always installed; check optional ones like the demos).
3. **Mode:** **Install, update or repair**.
4. **Execution – Record changes in request:** a workbench request. Packages, pulls, activation, launchpad content
   and SU24 values all go into it, so a transport landscape gets the same state. If a package of the root tree
   records changes, a real run without request stops before changing anything (`NO_REQUEST`).
5. **Test run only** checked, F8. The result list starts with a plan (repositories, catalogs, apps, job
   catalogs) and shows every step: what it would do, whether it is critical, reversible and transported
   (column EXPLAIN).
6. Uncheck **Test run only** and check **Do everything needed** (P_FORCE), F8 again. No popups: the run executes
   all steps including the critical ones. Without P_FORCE it executes the safe steps only; critical ones stay
   open (GO NEEDED) and run with a click on the row. In a system that is not on the state of the repositories
   (e.g. changed by hand), a real run executes every safe step at once: run single steps instead with a click in
   the action column of the test run's list.
7. The summary row at the top shows the verdict: green = nothing open, yellow = steps open or a warning, red =
   errors. After a real installation the kit runs the unit tests (risk level harmless) and ATC with the system
   default check variant for every repository (rows `VERIFY_UNIT`, `VERIFY_ATC`; switch off with `p_verify`).
   If the default variant does not exist, ATC is left out with a warning.

Uninstall works the same way (mode **Uninstall**). In this mode the screen shows for every repository whether
it is installed (objects in its packages: *installed, N object(s)*, *only empty packages*, *not installed*);
installed ones are checked. The Fiori step defaults to the last one (My user), so the uninstall removes
everything the app deployer created – choose a lower step to keep role or assignment. A real uninstall in
dialog asks for confirmation first (repositories, what is deleted, the request; *Cancel* is the default); test
runs and jobs do not ask. Authorization objects that a role still uses stay (warning `UNINST_AUTH_KEPT`);
everything else of the repositories goes, the kit (the reports in `$TMP`) stays.

If objects of a repository are locked in another open request, CTS cannot record their deletion in your
request. The kit then deletes nothing of that repository (warning `UNINST_LOCKED`, naming the request) and the
repositories it uses wait: release that request in SE09 (or enter it as request) and start the uninstall again.

abapGit messages of a pull or purge appear as one row (`PULL_LOG`, `UNINST_LOG`): how many objects failed,
three examples and the cause. The single messages are not in the result list: double-click the row to see them
in a popup. They are saved with the run as rows `LOG_DETAIL` (table `ZAIK_RUN_ITEM`).

Before the objects of a repository, the uninstall deletes the data that would otherwise be left behind:
scheduled jobs that run its code (`UNINST_JOB` – application jobs of its job catalogs, other jobs with a step
of its programs) and the application logs of its log objects in this client (`UNINST_APPLOG`). While such a job
is running, the repository waits (`UNINST_JOB_RUN`) – start the uninstall again when SM37 shows it finished.
Finished jobs stay for SAP's job reorganization; jobs and logs of other clients and systems stay as well
(nothing is transported – uninstall there too).

### Without dialog (job, tests)

All parameters – including the ones not on the screen (`s_repo`, `p_safe`, `s_go`, `p_nodisp`, `p_verify`,
package and Basis settings) – work with `SUBMIT`. F1 texts: method `show_help` in the report.

**One run at a time per system.** Two runs at once disturb each other (one pulls what the other purges). A run –
test runs included, any user, dialog or job – holds the lock `E_TABLE` on `ZAIK_INSTALL_AND_REPAIR` (SM12); a
second run stops at once with `KIT_RUNNING` and changes nothing. Start it again when the first has ended (SM37).
The dialog releases the lock while the result list is open and takes it again for a click on a step. A caller
that runs the kit several times in one session (e.g. uninstall, then install) is not blocked by itself.

**Fiori apps: deploy up to step** (radio buttons `p_lpdev`, `p_lpbas`, `p_lpusr`, valid for all apps of the
run): Developer (default) – catalog, launchpad apps, SU24 values; Basis – in addition role `p_role` with the
technical catalogs (text `p_rolds`) and business catalog `p_bcat` (local in this client), the role recorded in
`p_rltrk`; My user – in addition the role assigned to `p_user`. The kit hands the stage to the
[app deployer](#app-deployer) for every app. Role, role text and business catalog default to the proposals of the
installation descriptor (`launchpad.role`, `launchpad.roleDescription`, `launchpad.businessCatalog`). Uninstall
reverses the chosen stage. Findings `ROLE_*`, `BCAT_*`, `USER_*`, `NO_AUTH`: see the app deployer.

```abap
SUBMIT zaik_install_and_repair
  WITH p_inst   = abap_true      " or p_uninst
  WITH p_trkorr = 'A4HK900123'
  WITH p_test   = abap_false
  WITH p_force  = abap_true      " do everything needed (or: p_safe + s_go for chosen critical categories)
  WITH s_repo   = ...            " optional repositories by name, e.g. DEMOS
  WITH p_lpdev  = abap_true      " exactly one stage: p_lpdev, p_lpbas or p_lpusr
  WITH p_lpbas  = abap_false
  WITH p_lpusr  = abap_false
  WITH p_nodisp = abap_true
  AND RETURN.
IMPORT issues = lt_issues FROM MEMORY ID 'ZAIK_INSTALL_AND_REPAIR'.
```

Radio buttons: pass all of a group. `SUBMIT` keeps the default of a button that is not passed, so
`WITH p_lpusr = abap_true` alone leaves `p_lpdev` set too and the report stops with "More than one radio
button is active" (same for `p_inst` / `p_uninst`).

## Use it for your own project

1. **Split the project into repositories** below one root package, each repository with its own package
   (ABAP-PRC: Tools, Core, Demos, Tests below `ZABAP_PROCESSING_CENTER_ALL`).
2. **Write the installation descriptor** `installer/installation-descriptor.json` in the entry repository, branch
   `main` – see [Installation descriptor](#installation-descriptor) and the
   [ABAP-PRC descriptor](https://github.com/brandeis-consulting/abap-prc/blob/main/installer/installation-descriptor.json):
   - `rootPackage`; the kit creates the package of every repository and the packages for Fiori and authorization content below
     it. `packages` (parent and `languageVersion` `abapCloud` / `standardAbap`) lists only packages whose ABAP
     language version differs from their parent – abapGit would create them with the parent's version (ABAP-PRC:
     the `_NAC` packages with Standard ABAP below ABAP Cloud). The kit creates them before the pull; it never lets
     abapGit create a repository package (abapGit would create it without parent in component `HOME`). A package
     of the structure found without parent is moved below its parent (`PKG_PARENT`; `PKG_REPARENT`, critical,
     when it hangs below another one). New packages take software
     component and transport layer from the root package (Standard ABAP: `HOME` if the root's component allows
     ABAP Cloud only). Optional `templates` (one package per language version) override that.
   - `fioriAuthContent` (`abapCloud`, `standardAbap`): packages for the Fiori and authorization content that is
     in no repository – launchpad catalogs and apps, service groups, SU22 values. They must lie outside the
     repository packages, otherwise abapGit would try to delete the content on every pull. The kit moves such
     content found elsewhere in the root tree there (`FIORI_AUTH`) and offers to delete packages that are empty
     and no longer needed afterwards (`PKG_OBSOLETE`, critical). The earlier key `manualContent` is still read.
     Without this key the kit stops when such content lies in a repository package (`FAC_MISSING`: the next pull
     would try to delete it and fail) and warns when the repositories contain service bindings.
   - `repositories` in installation order with `optional` and `dependsOn`; `launchpad` catalogs (and optionally
     role and business catalog for the Basis steps). No name patterns: the kit takes the project's object
     names from the file lists of the repositories.
3. **Add the deployment data** for what abapGit cannot deliver to the same descriptor – keys `apps` and
   `jobCatalogs`, see [Deployment data](#deployment-data-apps-and-jobcatalogs). Example: the apps of ABAP-PRC,
   one entry per service binding with launchpad app (catalog, semantic object, action, UI5 app, BSP, tile texts
   per language) and the SU24 values of the service group, and the cleanup job catalog with its SU24 values. The
   kit creates them after the pull (once the service binding or job catalog exists below the root package) and
   deletes them on uninstall. Your repositories need no object of the kit.
4. **Run the kit** with your entry repository as **Entry repository (GitHub)**. Without a published descriptor you
   can pass it as JSON (`SUBMIT ... WITH p_desc = ...`).
5. **Single apps without Git:** use the [app deployer](#app-deployer) on its own – e.g. while developing a new
   app.

## Private repositories

Public repositories need no login. Private repositories go through an **SM59 destination** that holds the GitHub
token in the SAP secure store: the token is never on the kit's screen, in a variant, in a job or in the kit, and
nobody can read it back. Set up once per system:

1. **Token** on GitHub (Settings → Developer settings → Personal access tokens → Fine-grained tokens): resource
   owner = the owner of the repositories, repository access = only the repositories of the descriptor, permission
   *Contents: Read-only*, with an expiry date.
2. **Destination** in SM59: type **G** (HTTP connection to external server), e.g. `GIT_GENERAL`.
   - Technical settings: host `github.com`, service no. `443`, path prefix empty.
   - Logon & security: basic authentication, user = your GitHub user, password = the token; status of secure
     protocol: SSL **active**, SSL certificate `ANONYM` (as for abapGit).
   - The connection test should answer HTTP 200 (or 301).
3. **Run the kit** with the destination in **SM59 destination (github.com)** (`P_GITDST`), in dialog or as a job.

What the kit does with it:

- `GIT_DEST` tests the destination with a read of the entry repository and stops with a clear message when it is
  missing, has the wrong type, does not reach github.com (SSL: STRUST, client `ANONYM`) or GitHub refuses it
  (HTTP 401/403/404: token invalid, expired or without access to the repository).
- `GIT_EXIT` creates abapGit's user exit `ZCL_ABAPGIT_USER_EXIT` in `$TMP` (abapGit's own class API, not
  transported): abapGit then sends the requests for the repositories of the descriptor through the destination –
  the kit's pulls and abapGit's own screens, without login popup. Every other repository (e.g. public ones of other
  products) stays without login, so an expired token cannot stop them. A later private product with the same
  destination adds its repositories to the exit's list. abapGit calls exactly this class name, so there is one per system:
  an exit the kit created for another destination is adapted, a foreign exit is never changed – the finding names
  the line to add to its method `CREATE_HTTP_CLIENT`. Remove it by deleting the class (SE24); without the
  destination abapGit works as before.
- The installation descriptor of a private entry repository is not readable via `raw.githubusercontent.com`; the
  kit reads it through abapGit (and thus through the destination), or you pass it with `p_desc`.

Tested on S/4HANA 2025 with the private Error Center repositories (`GIT_GENERAL`).

## Installation descriptor

A file `installer/installation-descriptor.json` in the project's entry repository (branch `main`): root package,
packages for Fiori and authorization content, package structure with the ABAP language version of every package, repositories in
installation order (required or optional), launchpad catalogs, optional template packages, and the deployment data
of apps and job catalogs (`apps`, `jobCatalogs`). Packages that are
repository packages or packages for Fiori and authorization content need not be listed; `packages` is only needed for a package
with another ABAP language version than its parent (abapGit creates subpackages with the parent's version).
Example:
[ABAP-PRC](https://github.com/brandeis-consulting/abap-prc/blob/main/installer/installation-descriptor.json).

### Deployment data: apps and jobCatalogs

What abapGit cannot deliver is described in the installation descriptor, one entry per object:

| Key | Object (key field) | Describes |
| --- | --- | --- |
| `apps` | Service binding (`serviceBinding`) | `launchpadApp`: `catalog`, `semanticObject`, `action`, `ui5AppId`, `bsp`, `texts` (`langu`, `title`, `subtitle`); `su24`: SU24 values of the service group |
| `jobCatalogs` | Application job catalog (`jobCatalog`) | `su24`: SU24 values of the job catalog |

`su24` has `object` (`G4BA` or `SAJC`), `name` and `authorizations` – per authorization object `object`, `okflag`
and optional `fields` (`field`, `values`). The catalog of a launchpad app must be listed in `launchpad.catalogs`
(id and titles per language). An entry counts only when its service binding or job catalog exists below the root
package. Example:

```json
"apps": [
  {
    "serviceBinding": "ZUI_PRC_PROCESSED_MESSAGES_O4",
    "launchpadApp": {
      "catalog": "ZABAP_PROCESSING_CENTER",
      "semanticObject": "ABAP_PRC_ProcessedMessage",
      "action": "show",
      "ui5AppId": "abap.processing_center.processed_message",
      "bsp": "ZUIPRCPROCMSG",
      "texts": [ { "langu": "E", "title": "Processing Center", "subtitle": "Processed Message" } ]
    },
    "su24": {
      "object": "G4BA",
      "name": "ZUI_PRC_PROCESSED_MESSAGES_O4",
      "authorizations": [
        { "object": "S_START", "okflag": "X" },
        { "object": "ZPRC_PROC", "okflag": "Y",
          "fields": [ { "field": "ACTVT", "values": [ "03", "16" ] }, { "field": "ZPRCNAME" } ] }
      ]
    }
  }
],
"jobCatalogs": [
  {
    "jobCatalog": "ZAJC_PRC_CLEANUP_JOB",
    "su24": { "object": "SAJC", "name": "ZAJC_PRC_CLEANUP_JOB", "authorizations": [ { "object": "S_START", "okflag": "X" } ] }
  }
]
```

The [app deployer](#app-deployer) creates and deletes this content; the installer passes it the entries of the objects found below the root package as JSON and reads its result rows back.

## Modes

- **Install / update / repair** – one engine: an installation is a repair of an empty system. It also removes the
  package `ZAIK` of earlier kit versions once nothing uses it any more (`UNINST_AIK`).
- **Uninstall** – repositories in reverse order, launchpad content, scheduled jobs and application logs first.

A single app without Git (e.g. while developing it): the [app deployer](#app-deployer) on its own.

F1 on every field explains what happens, whether it is critical, reversible and transported.

## App deployer

`ZAIK_APP_DEPLOYER` ([`src/zaik_app_deployer.prog.abap`](src/zaik_app_deployer.prog.abap)) deploys one Fiori
app (OData V4 service binding) or application job catalog to the launchpad of an on-premise or private cloud ABAP
system – with SAP's own APIs, the way the role administration would do it by hand. It is a stand-alone tool for
the development system: one report, no text pool, no DDIC objects. The installer brings it into `$ZAIK`; without
the installer copy it into `$TMP` (SE38 or ADT), activate, run. Nothing depends on it. Useful in a sandbox or trial system where the developer is the administrator as well.

### Three steps

Chosen by check box – one per run, one after the other, or all in one run. Each step has its own block of fields;
only the fields of the chosen steps are required. Shared by all steps: service binding or job catalog and the
technical catalog.

| Step | What it does | Fields | Recorded in |
| --- | --- | --- | --- |
| 1 Developer | Technical launchpad catalog (UIAC, created if missing), launchpad app (UIAD: target mapping and tile, stable IDs) and SU24 default values (`S_START`) of the service binding or job catalog | Create catalog if missing, catalog title, semantic object, action, UI5 app ID, BSP application, tile title and subtitle, SU24 `S_START`, **package** (Standard ABAP), **workbench request** | The package and request on the screen |
| 2 Basis | PFCG role (created if missing): technical catalog in the menu, authorizations from SU24, profile generated. Business catalog (created if missing): references to the tiles and target mappings of the technical catalog | Role, create role if missing, role description, **customizing request**, business catalog, create business catalog if missing | Role: the customizing request (roles have no package). Business catalog: customizing of this client – no package, no request, repeat in every client |
| 3 My user | Assigns the role to a user (default: yourself), user comparison, clears the user's launchpad cache | User | – (user master of this client) |

Test run first (default): it lists what is missing and what each step would do (column EXPLAIN: what happens,
transport, reversible). Existing content is never overwritten, with one exception: SU24 values of an object
named in the input that differ are written again from the input (`SU24_UPDATE`; objects only in SU24 stay).

**Authorization values come from SU24 only.** The role gets the SU24 default values of its apps, merged with the
values maintained in PFCG (they stay); the deployer never adds `*`. A field without a default value stays open
(`ROLE_OPEN`) – then the role grants nothing for it until the role administration maintains it. Where every value
is meant (e.g. a monitor over all processes), the installation descriptor delivers `*` as the SU24 default value.
When an open field gets an SU24 value later, the next run merges it into the role.

**Roles of other origin** (not created by the deployer) are extended as well: catalogs into the menu, SU24 values
merged, the role assigned. Uninstall then removes only the catalog nodes from the menu and the assignment – the
role stays (`UNINST_MENU`). A role the deployer created is deleted on uninstall. SAP roles (`SAP_*`, `/SAP*`) are
never changed (`ROLE_FOREIGN`): copy them first. A cross-client business catalog only gets a hint.

**Uninstall** reverses the chosen steps (My user, Basis, Developer): removes the assignment, deletes or reduces the
role as above, removes the app's references from the business catalog, deletes launchpad app, SU24 values and
catalog.

### Authorizations

When the screen is shown, the deployer checks for every step the authorizations that SAP's APIs check (read from
their source). A step without them stays visible but locked, with a line naming what is missing (e.g.
`No authorization: S_USER_AGR ZMY_ROLE activity 22`). The APIs check again at run time; their errors are
`ERROR` results.

| Step | Authorization (checked in advance) | API |
| --- | --- | --- |
| Developer | `S_DEVELOP` object type `UIAC` and `UIAD` in the package, activity 01 (uninstall: 06); `S_DEVELOP` object type `SUSK`, activity 02 (uninstall: 06) | `CL_SUI_TM_CAT_WRITER`, `CL_SUI_TM_APP_WRITER` / `_MODIFIER`; `CL_SU2X_API` |
| Basis | `S_USER_AGR` for the role, activity 02 and 64, 01 if it is created, 21 with a request (uninstall: 06) | `PRGN_RFC_CREATE_AGR_MULTIPLE`, `CL_PFCG_MENU_MODIFY`, `PRGN_AUTO_GENERATE_PROFILE_NEW`, `PRGN_ACTIVITY_GROUP_DELETE` |
| My user | `S_USER_AGR` for the role, activity 22; `S_USER_GRP` for the user's group, activity 22 (or 02, by customizing) | `PRGN_RFC_ADD_USERS` / `PRGN_USER_ASSIGNMENT_CHANGE` |

Not checked in advance: `S_USER_STA` / `S_USER_VAL` for the menu applications and values (PFCG checks them per
value); the business catalog API has no authorization check of its own.

### Example

A new app `ZUI_MY_APP_O4` in your sandbox, everything in one run:

1. Start `ZAIK_APP_DEPLOYER`, check all three steps.
2. Object: service binding `ZUI_MY_APP_O4`, technical catalog `ZMY_CATALOG`.
3. Developer: semantic object `MyObject`, action `display`, UI5 app ID `my.app`, BSP application `ZMYAPP`, tile
   title, package `ZMY_FIORI_NAC` (Standard ABAP), workbench request.
4. Basis: role `ZMY_APP_USER`, business catalog `ZBC_MY_APP` (optional), customizing request (optional).
5. My user: your own user is the default.
6. F8 with **Test run only**, check the list, then again without it.

A program can call the deployer via `SUBMIT` with the content as JSON (`p_json`, several apps and catalogs) and
read its findings from memory ID `ZAIK_APP_DEPLOYER`.

## Run log

Every run of the installer (also a test run) writes one row into `ZAIK_RUN` and one row per finding into
`ZAIK_RUN_ITEM` – if the two tables exist (they come with `$ZAIK`; the installer reads them dynamically, so it also
runs without them). The findings also go to memory ID `ZAIK_INSTALL_AND_REPAIR` as before.

| `ZAIK_RUN` field | Content |
| --- | --- |
| `RUN_ID`, `PARENT_ID` | ID of the run; `P_PARENT` of a caller that groups several runs (e.g. uninstall and install) |
| `SYSTEM_ID`, `REPO_URL`, `RUN_MODE`, `STAGE`, `TEST_RUN` | system, entry repository, `INSTALL` / `UNINSTALL` / `KIT_UPDATE`, Fiori stage `DEV` / `BAS` / `USR`, test run |
| `STARTED_AT`, `FINISHED_AT` | UTC time stamps |
| `VERDICT`, `ERRORS`, `WARNINGS`, `OPEN_STEPS`, `SUMMARY` | `G` green, `Y` yellow, `R` red – as the summary row of the list |
| `RUN_USER`, `JOB_NAME`, `JOB_COUNT`, `TRKORR` | who, which background job, which request |

`ZAIK_RUN_ITEM` holds the rows of the result list (`PRIO`, `STATUS`, `CATEGORY`, object, `INFO`, `ACTION`,
`RESULT_TEXT`, `RISK`).

## License

MIT
