# ABAP Installation Kit

Installs, updates, repairs and uninstalls a set of abapGit repositories – at the push of a button, with a test run
first and every change recorded in your transport request. It also creates what abapGit cannot deliver: launchpad
catalogs and apps, SU24 default values.

Used by the [ABAP Processing Center](https://github.com/brandeis-consulting/abap-prc); usable for any project that
follows the two contracts below.

## Contents

| Path | What |
| --- | --- |
| [`installer/zaik_install_and_repair.abap`](installer/zaik_install_and_repair.abap) | The installer: one report, no DDIC objects, no text pool. Paste it into `$TMP` and run it. Not an abapGit object, so an uninstall never deletes it. |
| [`installer/zaik_app_deployer.abap`](installer/zaik_app_deployer.abap) | The app deployer `ZAIK_APP_DEPLOYER`: checks, creates and deletes launchpad catalogs, launchpad apps and SU24 values. The installer installs it into `$TMP` itself (step `DEPLOYER`) and calls it; on its own it deploys one app without Git (values on the screen). |
| [`src/`](src/) | The deployment descriptor contract (package `ZAIK`): enhancement spot `ZAIK_DEPLOYMENT_DESCRIPTORS` with one BAdI per object type. The installer installs it itself before the first project repository. |

## Install the kit

Requirements: an on-premise or private cloud ABAP system (tested on S/4HANA 2023 and 2025) with the [abapGit developer version](https://docs.abapgit.org/user-guide/getting-started/install.html)
(report `ZABAPGIT`, the kit calls its API).

1. SE38 (or ADT): create report `ZAIK_INSTALL_AND_REPAIR` in `$TMP`.
2. Paste [`installer/zaik_install_and_repair.abap`](installer/zaik_install_and_repair.abap), activate.
3. Run it. Every field has F1 help. Nothing else is needed: the kit creates the contract package `ZAIK` (this
   repository's `src/`) itself before the first project repository.

To update the kit, paste the new version over the old one.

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

Uninstall works the same way (mode **Uninstall**, all repositories checked by default). Authorization objects
that a role still uses stay (warning `UNINST_AUTH_KEPT`); everything else of the repositories goes, the package
`ZAIK` and the kit stay.

**Deploy one app** shows only service binding, package for launchpad content, request and test run.

### Without dialog (job, tests)

All parameters – including the ones not on the screen (`s_repo`, `p_safe`, `s_go`, `p_nodisp`, `p_verify`,
package and Basis settings) – work with `SUBMIT`. F1 texts: method `show_help` in the report.

```abap
SUBMIT zaik_install_and_repair
  WITH p_inst   = abap_true      " or p_uninst
  WITH p_trkorr = 'A4HK900123'
  WITH p_test   = abap_false
  WITH p_force  = abap_true      " do everything needed (or: p_safe + s_go for chosen critical categories)
  WITH s_repo   = ...            " optional repositories by name, e.g. DEMOS
  WITH p_nodisp = abap_true
  AND RETURN.
IMPORT issues = lt_issues FROM MEMORY ID 'ZAIK_INSTALL_AND_REPAIR'.
```

## Use it for your own project

1. **Split the project into repositories** below one root package, each repository with its own package
   (ABAP-PRC: Tools, Core, Demos, Tests below `ZABAP_PROCESSING_CENTER_ALL`).
2. **Write the installation descriptor** `installer/installation-descriptor.json` in the entry repository, branch
   `main` – see [Contract 1](#contract-1-installation-descriptor) and the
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
3. **Add deployment descriptors** for what abapGit cannot deliver – see
   [Contract 2](#contract-2-deployment-descriptors). Example: the run app of ABAP-PRC, service binding
   `ZUI_PRC_RUN_O4`, with class
   [`ZCL_PRC_DEPL_APP_RUN`](https://github.com/brandeis-consulting/abap-prc/blob/main/src/zabap_prc_ac/zabap_prc_run_app/zcl_prc_depl_app_run.clas.abap)
   and its BAdI implementation `ZPRC_DEPL_APP_RUN` (filter `SERVICE_BINDING = 'ZUI_PRC_RUN_O4'`): launchpad app
   (catalog, semantic object, action, UI5 app, BSP, tile texts per language) and the SU24 values of the service
   group. The kit creates them after the pull and deletes them on uninstall. Job catalogs work the same way with
   `ZAIK_APP_JOB_DEPLOYMENT`
   ([example](https://github.com/brandeis-consulting/abap-prc/blob/main/src/zabap_prc_ac/zabap_prc_cleanup_job/zcl_prc_depl_job_cleanup.clas.abap)).
   Your repository then depends on this repository's package `ZAIK` (the kit installs it first).
4. **Run the kit** with your entry repository as **Entry repository (GitHub)**. Without a published descriptor you
   can pass it as JSON (`SUBMIT ... WITH p_desc = ...`).
5. **Single apps without Git:** run `ZAIK_APP_DEPLOYER` (copy it into `$TMP` like the installer) with service
   binding, catalog, semantic object, action, UI5 app ID, BSP and tile texts on the screen – it creates the
   launchpad app and the SU24 start authorization; useful while developing a new app.

## Private repositories

The kit never asks for or stores GitHub credentials. Public repositories need no login. For a private repository:

- Run the kit in dialog (SE38), not as a job. When GitHub refuses access, abapGit shows its own login popup; enter
  a GitHub user and a personal access token with read access there. The kit does not see them. *Not tested yet.*
- If that does not work, register the repository once in abapGit with login (package as in the descriptor), then
  run the kit again.
- The installation descriptor of a private entry repository cannot be read via `raw.githubusercontent.com`; the
  kit then reads it through abapGit, or you pass it with `p_desc`.

## Contract 1: installation descriptor

A file `installer/installation-descriptor.json` in the project's entry repository (branch `main`): root package,
packages for Fiori and authorization content, package structure with the ABAP language version of every package, repositories in
installation order (required or optional), launchpad catalogs, optional template packages. Packages that are
repository packages or packages for Fiori and authorization content need not be listed; `packages` is only needed for a package
with another ABAP language version than its parent (abapGit creates subpackages with the parent's version).
Example:
[ABAP-PRC](https://github.com/brandeis-consulting/abap-prc/blob/main/installer/installation-descriptor.json).

## Contract 2: deployment descriptors

One BAdI implementation next to each object, filter = object name:

| Object | BAdI | Filter | Interface | Describes |
| --- | --- | --- | --- | --- |
| Service binding | `ZAIK_FIORI_APP_DEPLOYMENT` | `SERVICE_BINDING` | `ZIF_AIK_FIORI_APP_DEPLOYMENT` | launchpad app, SU24 values of the service group |
| Application job catalog | `ZAIK_APP_JOB_DEPLOYMENT` | `JOB_CATALOG` | `ZIF_AIK_APP_JOB_DEPLOYMENT` | SU24 values of the job catalog |

The installer knows these BAdIs explicitly; a new kind of object needs a new installer version.

## Modes

- **Install / update / repair** – one engine: an installation is a repair of an empty system.
- **Uninstall** – repositories in reverse order, launchpad content first. The contract package `ZAIK` stays (other
  projects may use it).
- **Deploy one app** – launchpad app and SU24 values of a single service binding from its deployment descriptor,
  without Git.

F1 on every field explains what happens, whether it is critical, reversible and transported.

## License

MIT
