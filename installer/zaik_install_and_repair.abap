*&---------------------------------------------------------------------*
*& Report ZAIK_INSTALL_AND_REPAIR
*&---------------------------------------------------------------------*
*& ABAP Installation Kit (github.com/brandeis-consulting/
*& abap-installation-kit)
*&
*& Installs, updates, repairs and uninstalls a set of abapGit
*& repositories via the abapGit API (no popups) and repairs what partial
*& or failed pulls leave behind. Everything project-specific comes from
*& the installation descriptor of the project (example: ABAP-PRC,
*& installation.md in its documentation).
*&
*& Installation descriptor: installer/installation-descriptor.json in
*& the entry repository (P_URL), read via HTTPS from
*& raw.githubusercontent.com (branch main), else through abapGit. It
*& names the root package, the packages for Fiori and authorization
*& content, optional template packages, the package structure with the ABAP language version
*& of every package, the repositories (order = installation order,
*& optional or required, dependencies), the launchpad catalogs, role
*& and business catalog, and the deployment data of apps and job
*& catalogs (keys apps and jobCatalogs). The project's object names come
*& from the file lists of the repositories (abapGit), not from the
*& descriptor. P_DESC (SUBMIT only) passes the descriptor as JSON instead.
*&
*& Modes: "Install / update / repair" (one engine: an installation is a
*& repair of an empty system) or "Uninstall". A single app without Git:
*& report ZAIK_APP_DEPLOYER (see below). Visible settings: entry
*& repository, root package, repositories, request, test run, P_FORCE.
*& All other settings are not on the screen (SUBMIT only, values from the
*& descriptor); F1 on every field explains what happens.
*&
*& Flow: the kit always checks everything (read only). Dialog: the
*& repositories are check boxes (required ones always included), a real
*& run executes the SAFE steps, CRITICAL ones only with P_FORCE or a
*& click on the row. SUBMIT/background: S_REPO (repository names,
*& empty = required ones; uninstall: all), P_SAFE (execute SAFE steps),
*& S_GO (CRITICAL categories with an explicit go). Detection and repair
*& repeat in rounds (up to 16) while there is progress, so one run
*& installs everything.
*&
*& Safety and transport (rules of the kit - also for a customer's main
*& development system):
*&  - SAFE repairs use official APIs only (abapGit API, package API
*&    IF_PACKAGE, TR_TADIR_INTERFACE, RS_CORR_INSERT, worklist API) and
*&    record every changed object in request P_TRKORR, so that a
*&    transport landscape receives the same state. A normal installation
*&    consists of SAFE steps only.
*&  - CRITICAL repairs (column RISK) change tables directly where SAP
*&    offers no API, delete data, or uninstall. They run only when they
*&    have an explicit go (P_FORCE, click on the row, S_GO).
*&    Without that they stay open with result "GO NEEDED". Column
*&    EXPLAIN states for every category what is done, how it reaches a
*&    transport system, the long-term effect and whether it is
*&    reversible - read it in the test run before giving the go.
*&  - Every run starts as test run (P_TEST = X): nothing is changed; the
*&    list shows what every step would do (status TESTED).
*&
*& Priorities (a lower priority is checked only when the higher ones
*& have no open repair - repairing objects in wrong packages is useless):
*& Prio 0 - precondition:
*&  KIT_RUNNING   another run of the kit is active on the system (any
*&                user, dialog or job): two runs disturb each other (one
*&                pulls what the other purges) - the run stops at once,
*&                start it again when the other has ended (SM37, SM12)
*&  GIT_DEST      private repositories (P_GITDST): the SM59 destination is
*&                missing or GitHub refuses it (token invalid, expired or
*&                without read access to the entry repository)
*&  GIT_EXIT      private repositories (P_GITDST): abapGit needs its user
*&                exit ZCL_ABAPGIT_USER_EXIT to send requests to github.com
*&                through the destination - created by the kit in $TMP
*&                when there is none (a foreign exit: hint with the code)
*&  NO_DESCRIPTOR installation descriptor not readable or invalid
*&  ROOT_MISSING  root package P_ALL does not exist (the customer creates
*&                it as ABAP for Cloud Development; new packages take its
*&                software component and transport layer)
*&  ROOT_LANG     root package is not ABAP for Cloud Development (hint:
*&                the root belongs to the customer: set it in SE21/ADT)
*&  ABAPGIT_ABSENT abapGit developer version not installed
*&  NO_REQUEST    real run without P_TRKORR, but a package of the root
*&                tree records changes (new packages inherit the root's
*&                recording): stop before anything is changed
*&  FAC_MISSING   Fiori and authorization content (G4BA, SUSH, ...) in a
*&                repository tree and no package for it in the descriptor
*&                (fioriAuthContent): abapGit would delete it on the next
*&                pull, the deletion fails and the whole pull stops
*& Prio 1 - packages (only the tree below the root package):
*&  PKG_MISSING   package of the descriptor structure missing: created
*&                via CL_PACKAGE_FACTORY with the language version of the
*&                descriptor, recorded in P_TRKORR
*&  PKG_PARENT    package of the descriptor structure (e.g. a repository
*&                package created by abapGit) without parent: moved below
*&                its parent with component and transport layer by rule
*&                (package API, recorded in P_TRKORR); PKG_REPARENT, when
*&                it has another parent: the same, CRITICAL
*&  PKG_ATTR      software component, transport layer and change
*&                recording differ from the template of the same language
*&                version (P_TPLAC / P_TPLNAC, they differ per system;
*&                without template: the root package);
*&                Standard ABAP needs a component that allows it
*&                (ABAP_LANGU_SWCMP), else HOME. Set via
*&                IF_PACKAGE->SET_ALL_ATTRIBUTES, recorded in P_TRKORR
*&  PKG_TEXT      short text differs from package.devc.xml of the
*&                repository: abapGit would reset the package on pull
*&                (Standard ABAP, HOME, no parent) - set via package API
*&  PKG_LANG      language version differs from the descriptor: set via
*&                IF_PACKAGE->SET_ALL_ATTRIBUTES (sign PACKKIND),
*&                recorded in P_TRKORR. Packages not in the
*&                descriptor take the language version of the nearest
*&                parent that is; the root is ABAP for Cloud Development
*&  FIORI_AUTH    Fiori and authorization content (service group, SU22
*&                values, technical catalog, launchpad app, object types:
*&                G4BA SUSH UIAC UIAD NONT RONT) elsewhere in the root
*&                tree: move to P_FAC / P_FACNAC - in a repository tree
*&                abapGit tries to delete it on every pull (UIAD only from
*&                outside the repositories)
*&  PKG_OBSOLETE  empty package of the root tree that nothing asks for
*&                (descriptor, repository, content package), e.g. of an
*&                earlier name: delete (CRITICAL, abapGit API, recorded)
*& Prio 2 - installation (order of the descriptor; a repository waits
*& for the repositories it depends on):
*&  REPO_MISSING  no abapGit repository for the package: register it
*&                (branch main, folder logic FULL, language version any)
*&  TADIR_DELFLAG object exists, but its TADIR entry has the deletion flag
*&                (deleted, request cleaned up, pulled again): abapGit
*&                sees it as missing - clear the flag
*&  (P_UNINST)    uninstall instead: repositories in reverse order, one
*&                step per round - UNINST_LP launchpad content and SU24
*&                values of the repository (with P_LPBAS/P_LPUSR also the steps
*&                My user and Basis of the app deployer) first, then
*&                UNINST_JOB scheduled jobs that run its code (application
*&                jobs of its job catalogs, jobs with a step of its
*&                programs; running ones: UNINST_JOB_RUN, the repository
*&                waits), UNINST_APPLOG application logs of its log
*&                objects (this client),
*&                UNINST_OBJ abapGit purge (rest via the
*&                delete passes, ghosts incl. APIS/AUTH removed), UNINST_PKG
*&                empty packages bottom-up (TADIR deletion flags of the open
*&                request removed first), UNINST_REPO registration; with all
*&                repositories also the root tree (the empty root package
*&                stays)
*&  UNINST_LOCKED objects of the repository are locked in another open
*&                request: nothing of it is deleted, the row says which
*&                request to release (SE09); the repositories it uses wait
*&  UNINST_AUTH_KEPT authorization objects (and their fields) that a role
*&                or SU24 values outside the repositories still use: they
*&                stay, the rest of the repository is gone
*&  REPO_I18N     only translation files (.i18n.*) differ: not importable
*&                on every release, a pull does not change them (hint)
*&  REPO_RELEASE  the repository contains packages for a newer release
*&                (name suffix _YYYY, e.g. ZABAP_PRC_EVENTS_SE_2025 needs
*&                SAP_BASIS 816): exclude their folders in the local
*&                abapGit settings (exclude_remote_paths) before the pull
*&  TRANSPORT_MIX packages of one repository record into different routes
*&                (local and transportable) or do not match the request
*&                P_TRKORR: abapGit takes one request per pull, CTS would
*&                ask with a popup (dump in background) - align the
*&                transport layer of the templates first, no pull
*&  REPO_PULL     objects differ from GitHub: pull without popups
*&                (overwrite yes, data loss no, request P_TRKORR)
*&  REPO_WAITING  the step waits for an earlier step (hint)
*&  REPO_ERROR    abapGit error, e.g. private repository (SM59 destination
*&                with a GitHub token in P_GITDST, see GIT_DEST)
*&  INACTIVE      inactive objects below the root: mass activation in up
*&                to 5 passes while the number decreases (without packages
*&                of a newer release); objects not yet recorded are put
*&                into P_TRKORR first (otherwise: "not locked in a
*&                transport request")
*&  RELEASE_OBJ objects (any type, active or only a draft) in packages
*&                of a newer release: they cannot work on this release -
*&                deleted via the abapGit API (dependency order), the
*&                empty package stays; the folder is excluded (REPO_RELEASE)
*& Prio 3 - objects: all checks below.
*&
*& Check after a real installation (P_VERIFY, changes nothing), per
*& repository:
*&  VERIFY_UNIT   ABAP Unit tests (risk level harmless); failures = error
*&  VERIFY_ATC    ATC with the system default check variant; priority 1
*&                findings = warning (e.g. Standard ABAP objects checked
*&                with an ABAP Cloud variant report by design)
*&
*& Single source: no text pool and no DDIC objects needed - copy the
*& source into any system (like abapGit standalone) and run it. The
*& abapGit API is called from a subroutine pool generated at runtime, so
*& the kit has no static dependency on abapGit or on the installed
*& repositories - and the installed repositories none on the kit.
*&
*& The kit itself (prio 0, every run):
*&  KIT_OUTDATED  this report differs from installer/
*&                zaik_install_and_repair.abap on GitHub (P_KITSRC): the
*&                step writes that version over this report (syntax
*&                check first), the run stops - start it again
*&                (P_KITCHK = space: no check)
*&  KIT_UPDATE    its tools - app deployer ZAIK_APP_DEPLOYER, run log
*&                ZAIK_RUN/_ITEM - are the
*&                abapGit repository of the kit (/src, P_KITURL) in the
*&                local package P_KITPKG ($ZAIK below $TMP): created,
*&                registered and pulled first (P_KITUPD; P_KITONL: only
*&                that). Not transported, no project depends on it
*&  KIT_WAITING   the former package ZAIK is registered with the same
*&                repository: KIT_UPDATE after UNINST_AIK
*&
*& Deployment data (launchpad app, SU24 values) comes only from the
*& installation descriptor, keys apps (per service binding) and
*& jobCatalogs (per application job catalog); productive code does not
*& depend on the kit. Checking, creating and deleting this content is done by the app
*& deployer ZAIK_APP_DEPLOYER (src/zaik_app_deployer.prog.abap, package
*& $ZAIK; a stand-alone tool, usable without the kit). It comes with
*& KIT_UPDATE; the kit calls it with the content as
*& JSON, the packages, requests and - with P_LPBAS/P_LPUSR - role, business
*& catalog and user; its findings appear in the kit's list. Its steps,
*& parameters and authorizations: header of the deployer and README.
*&
*& Git problems (caused by partial or failed pulls):
*&  ORPHAN_TADIR  TADIR entry without object (SMIM without MIME folder,
*&                DCLS without source, package without TDEVC, SOTR
*&                without OTR texts, ...); locked in an open request (the
*&                request records the deletion): hint, removed after release
*&  DRAFT_NOTADIR source without TADIR (e.g. MDE that ADT cannot delete)
*&  NO_PACKAGE    TADIR entry without valid package
*&  LANG_DASH     ABAP language version '-' (abapGit setting "Ignore")
*&  WORKLIST      entry in the inactive worklist without TADIR
*&  G4BA_NOHASH   service group from a table copy: no USOBHASH
*&  LOCK_ORPHAN   lock (TLOCK) without entry in the request
*& Follow-up tasks (after the installation):
*&  SRVB_NO_G4BA  service binding not activated (no service group)
*&  G4BA_NOPUBL   service group not published (/IWFND/V4_ADMIN)
*&  SU24_EMPTY    application registered, but no SU24 values
*&  APP_AUTH      per application (service group, job catalog): which
*&                authorizations it needs (S_START for the app, SU24
*&                proposals) and whether P_USER has them - read only
*&  AUTH_REQUEST  ready-to-send request for the role administration
*&                (Basis) when P_USER lacks authorizations
*& Content abapGit cannot deliver (defined by the installation
*& descriptor: apps - launchpad app and SU24 of a service binding;
*& jobCatalogs - SU24 of a job catalog; launchpad.catalogs - technical
*& catalogs; created with SAP's own APIs by the app deployer, in
*& P_TRKORR):
*&  LP_CATALOG    technical launchpad catalog (UIAC) missing
*&  LP_APP        launchpad app descriptor item (UIAD) missing
*&  GW_CACHE      after a pull/uninstall: gateway cache and UI5 app
*&                index refreshed (done automatically)
*&  LP_BROKEN_REF business catalogs point to apps of the technical
*&                catalog that no longer exist (hint)
*&  SU24_MISSING  SU24 default values of an application missing
*&  SU24_WAITING  application not registered yet (activate the binding)
*&  CONTENT       which objects have deployment data (every run)
*&  CONTENT_ERROR content that cannot be created (e.g. an app in a
*&                catalog the descriptor does not name; app deployer)
*& Clean-up of earlier kit versions:
*&  UNINST_AIK    package ZAIK (contract of the former BAdI deployment
*&                descriptors) still installed: deleted with its objects
*&                and abapGit registration (CRITICAL, abapGit API, in
*&                P_TRKORR); only a hint while objects outside ZAIK still
*&                use it (BAdI implementations, references to ZIF_AIK_*)
*& Basis steps (optional: P_LPBAS or P_LPUSR): the app deployer runs
*& its steps Basis and My user as well (uninstall: UNINST_LP reverses
*& them - assignment, the role if the deployer or the kit created it,
*& else the catalogs in its menu, the references of the apps in P_BCAT):
*&  ROLE_UPDATE   role P_ROLE (also an existing one) with the technical
*&                catalog(s), SU24 authorizations merged (no *) and
*&                generated profile (PFCG APIs, recorded in P_RLTRK)
*&  ROLE_OPEN     fields without a default value stay open (hint)
*&  ROLE_WAITING  the technical catalog does not exist yet (hint)
*&  ROLE_FOREIGN  P_ROLE is an SAP role (SAP_*): never changed
*&  BCAT_UPDATE   business catalog P_BCAT references all apps of the
*&                technical catalog(s) - LOCAL: customizing of this
*&                client, not transported (repeat in every client)
*&  BCAT_FOREIGN  P_BCAT is cross-client (configuration): not changed
*&  USER_ASSIGN   P_ROLE assigned to P_USER (added, others stay)
*&  USER_WAITING  the role does not exist yet (hint)
*&  NO_AUTH       the user lacks authorizations of SAP's APIs for a
*&                step of the deployer: step skipped (hint)
*& Project-specific hint (ABAP-PRC):
*&  USER_NO_MAIL  the user running the kit has no mail address
*& Tool (P_WL):
*&  TO_WORKLIST   puts CDS/RAP objects into the inactive worklist so that
*&                one mass activation activates them (e.g. views that
*&                have errors but are not inactive)
*&
*& After the run: action per row by click (test run and confirmation
*& first; the confirmation is the go for a critical row). The last row of
*& every run (SUMMARY) counts what was done, what is open, what needs a
*& go and what failed.
*&
*& Run log (tables of the kit's package, written only if they exist):
*& ZAIK_RUN one row per run (system, repository, mode INSTALL/UNINSTALL/
*& KIT_UPDATE, Fiori stage, test run, start, end, VERDICT G/Y/R, errors,
*& warnings, open steps, summary, user, job, request, PARENT_ID = P_PARENT
*& of a caller), ZAIK_RUN_ITEM one row per finding (STATUS
*& OPEN/HINT/TESTED/DONE/ERROR/WARNING, KIND, CATEGORY, object, package,
*& INFO = what is wrong and why it matters, ACTION = the repair the
*& report offers, RESULT = result of test run or repair). Evaluated by
*& SQL, e.g. by an AI assistant. The findings are also exported to memory ID
*& ZAIK_INSTALL_AND_REPAIR (IMPORT issues ... after SUBMIT).
*& P_NODISP runs without ALV (for SUBMIT from tests).
*&
*& Dialog: the repositories are check boxes on the screen (from the
*& descriptor of P_URL; in uninstall mode with their state - installed,
*& number of objects - read from their packages), a real run executes the
*& SAFE steps; P_FORCE ("do everything needed") is the go for all CRITICAL
*& steps, otherwise they stay open (GO NEEDED, click on the row). The only
*& popup: a real uninstall asks for confirmation (dialog only, not in jobs
*& or SUBMIT). Uninstall removes the Fiori content up to the last step
*& (role and assignment too) unless a lower step is chosen.
*&---------------------------------------------------------------------*
REPORT zaik_install_and_repair.

TABLES: tadir, tdevc, sscrfields.
DATA gv_category TYPE c LENGTH 14.    " for S_GO
DATA gv_repo     TYPE c LENGTH 40.    " for S_REPO (repository names of the installation descriptor)
DATA gv_desc_url TYPE string.         " repository whose descriptor defaults are on the screen
DATA gv_repo_key TYPE string.         " mode and URL for which the repository check boxes got defaults
DATA gv_load     TYPE abap_bool.      " descriptor requested on the screen ("Load" or Enter)
DATA gv_mode_click TYPE abap_bool.    " the user switched the mode: the Fiori step gets the mode's default

" Single source: all labels are set in INITIALIZATION (no text pool, no
" DDIC objects needed), so the report can be copied into any system.
" Order on the screen: project (entry repository, Load, repositories), mode, execution.
SELECTION-SCREEN BEGIN OF BLOCK b0 WITH FRAME TITLE t_b00.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_url FOR FIELD p_url.
    PARAMETERS p_url TYPE c LENGTH 132 VISIBLE LENGTH 38 LOWER CASE
                     DEFAULT 'https://github.com/brandeis-consulting/abap-prc'.
    " reads the installation descriptor of the entry repository again (repositories, defaults)
    SELECTION-SCREEN PUSHBUTTON 73(10) b_load USER-COMMAND load.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_all FOR FIELD p_all.
    PARAMETERS p_all TYPE devclass.
  SELECTION-SCREEN END OF LINE.
  " repositories of the installation descriptor, one check box each - only after Load or Enter
  " (labels and visibility from the descriptor of P_URL; in install mode the required ones are
  " always set). Without dialog: S_REPO
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r1 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r1 FOR FIELD p_r1.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r2 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r2 FOR FIELD p_r2.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r3 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r3 FOR FIELD p_r3.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r4 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r4 FOR FIELD p_r4.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r5 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r5 FOR FIELD p_r5.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r6 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r6 FOR FIELD p_r6.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r7 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r7 FOR FIELD p_r7.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_r8 AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(75) t_r8 FOR FIELD p_r8.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b0.

SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE t_b01.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_inst RADIOBUTTON GROUP mode DEFAULT 'X' USER-COMMAND mode.
    SELECTION-SCREEN COMMENT 3(60) t_inst FOR FIELD p_inst.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_uninst RADIOBUTTON GROUP mode.
    SELECTION-SCREEN COMMENT 3(60) t_uninst FOR FIELD p_uninst.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE t_b02.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_trkorr FOR FIELD p_trkorr.
    PARAMETERS p_trkorr TYPE trkorr.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_test AS CHECKBOX DEFAULT abap_true.
    SELECTION-SCREEN COMMENT 3(60) t_test FOR FIELD p_test.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_force AS CHECKBOX DEFAULT abap_false.
    SELECTION-SCREEN COMMENT 3(70) t_force FOR FIELD p_force.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b2.

" Fiori apps of the installation descriptor: up to which step of the app deployer (for all apps)
SELECTION-SCREEN BEGIN OF BLOCK b3 WITH FRAME TITLE t_b03.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_lpdev RADIOBUTTON GROUP lp DEFAULT 'X'.
    SELECTION-SCREEN COMMENT 3(75) t_lpdev FOR FIELD p_lpdev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_lpbas RADIOBUTTON GROUP lp.
    SELECTION-SCREEN COMMENT 3(75) t_lpbas FOR FIELD p_lpbas.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_lpusr RADIOBUTTON GROUP lp.
    SELECTION-SCREEN COMMENT 3(75) t_lpusr FOR FIELD p_lpusr.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b3.

" private repositories only: an SM59 destination (type G, github.com) holds the GitHub token in the
" secure store - no token on the screen, in a variant or in the kit (GIT_DEST, GIT_EXIT)
SELECTION-SCREEN BEGIN OF BLOCK b4 WITH FRAME TITLE t_b04.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_gitdst FOR FIELD p_gitdst.
    PARAMETERS p_gitdst TYPE rfcdest.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b4.

" Not on the screen - SUBMIT and jobs only (the dialog takes the values of the installation
" descriptor; P_FORCE is the go for critical steps). F1 texts: method SHOW_HELP and the header.
" repositories by name (dialog: check boxes); SAFE steps without asking; go for CRITICAL categories;
" no list and no popups
SELECT-OPTIONS s_repo FOR gv_repo NO INTERVALS LOWER CASE NO-DISPLAY.
PARAMETERS p_safe TYPE abap_bool NO-DISPLAY.
SELECT-OPTIONS s_go FOR gv_category NO INTERVALS NO-DISPLAY.
PARAMETERS p_nodisp TYPE abap_bool NO-DISPLAY.
" packages and object set (defaults from the installation descriptor)
PARAMETERS p_tplac TYPE devclass NO-DISPLAY.
PARAMETERS p_tplnac TYPE devclass NO-DISPLAY.
PARAMETERS p_fac TYPE devclass NO-DISPLAY.
PARAMETERS p_facnac TYPE devclass NO-DISPLAY.
SELECT-OPTIONS s_root FOR tdevc-devclass NO INTERVALS NO-DISPLAY.
SELECT-OPTIONS s_pref FOR tadir-obj_name NO INTERVALS NO-DISPLAY.
" Basis steps (optional, usually the role administration does them): passed to the app deployer, its
" steps Basis (role, business catalog - local in this client only) and My user; role and business
" catalog: proposals of the descriptor, empty = none
PARAMETERS p_user TYPE xubname DEFAULT sy-uname NO-DISPLAY.
PARAMETERS p_role TYPE agr_name NO-DISPLAY.
PARAMETERS p_rolds TYPE c LENGTH 80 LOWER CASE NO-DISPLAY.
PARAMETERS p_bcat TYPE c LENGTH 35 NO-DISPLAY.
PARAMETERS p_rltrk TYPE trkorr NO-DISPLAY.
" values of single repairs, the worklist tool (TO_WORKLIST) and the check after the installation
" (VERIFY_UNIT, VERIFY_ATC)
PARAMETERS p_target TYPE devclass NO-DISPLAY.
PARAMETERS p_langv TYPE c LENGTH 1 DEFAULT '5' NO-DISPLAY.
PARAMETERS p_wl TYPE abap_bool NO-DISPLAY.
PARAMETERS p_verify TYPE abap_bool DEFAULT abap_true NO-DISPLAY.

" installation descriptor as JSON instead of reading it from GitHub (SUBMIT only: tests, projects
" without a descriptor on GitHub)
PARAMETERS p_desc TYPE string NO-DISPLAY.
" the kit itself (KIT_CHECK, KIT_UPDATE): this report is a single source outside abapGit; its tools
" (app deployer, run log) are the abapGit repository P_KITURL in the local package
" P_KITPKG. P_KITCHK: compare this report with P_KITSRC (raw URL, empty = branch main of the kit's
" repository) and stop when it differs. P_KITUPD: register and pull P_KITPKG first. P_KITONL: only
" that (e.g. a scheduled agent before its runs). P_PARENT: run of a caller this run belongs to
PARAMETERS p_kitchk TYPE abap_bool DEFAULT abap_true NO-DISPLAY.
PARAMETERS p_kitupd TYPE abap_bool DEFAULT abap_true NO-DISPLAY.
PARAMETERS p_kitonl TYPE abap_bool NO-DISPLAY.
PARAMETERS p_kiturl TYPE string NO-DISPLAY.
PARAMETERS p_kitpkg TYPE devclass DEFAULT '$ZAIK' NO-DISPLAY.
PARAMETERS p_kitsrc TYPE string NO-DISPLAY.
PARAMETERS p_parent TYPE sysuuid_x16 NO-DISPLAY.


" Installation descriptor (installer/installation-descriptor.json of the entry repository): the contract with
" the project - the kit itself contains no project-specific values
CLASS lcl_descriptor DEFINITION FINAL.
  PUBLIC SECTION.
    TYPES: BEGIN OF ty_pair,
             abap_cloud    TYPE string,
             standard_abap TYPE string,
           END OF ty_pair,
           BEGIN OF ty_package,
             name             TYPE string,
             parent           TYPE string,    " ROOT = root package
             language_version TYPE string,    " abapCloud / standardAbap
             description      TYPE string,
           END OF ty_package,
           BEGIN OF ty_repository,
             name        TYPE string,
             url         TYPE string,
             package     TYPE string,
             optional    TYPE abap_bool,
             depends_on  TYPE string_table,
             description TYPE string,
           END OF ty_repository,
           BEGIN OF ty_title,
             langu    TYPE string,
             title    TYPE string,
             subtitle TYPE string,
           END OF ty_title,
           BEGIN OF ty_catalog,
             id     TYPE string,
             titles TYPE STANDARD TABLE OF ty_title WITH EMPTY KEY,
           END OF ty_catalog,
           BEGIN OF ty_launchpad,
             catalogs         TYPE STANDARD TABLE OF ty_catalog WITH EMPTY KEY,
             role             TYPE string,
             role_description TYPE string,
             business_catalog TYPE string,
           END OF ty_launchpad,
           " deployment data of an app or job catalog (keys apps / jobCatalogs): launchpad app and
           " SU24 default values - what abapGit cannot deliver
           BEGIN OF ty_launchpad_app,
             catalog         TYPE string,
             semantic_object TYPE string,
             action          TYPE string,
             ui5_app_id      TYPE string,
             bsp             TYPE string,
             texts           TYPE STANDARD TABLE OF ty_title WITH EMPTY KEY,
           END OF ty_launchpad_app,
           BEGIN OF ty_field,
             field  TYPE string,
             values TYPE string_table,
           END OF ty_field,
           BEGIN OF ty_authorization,
             object TYPE string,
             okflag TYPE string,
             fields TYPE STANDARD TABLE OF ty_field WITH EMPTY KEY,
           END OF ty_authorization,
           BEGIN OF ty_su24,
             object         TYPE string,    " G4BA (service group) or SAJC (job catalog)
             name           TYPE string,
             authorizations TYPE STANDARD TABLE OF ty_authorization WITH EMPTY KEY,
           END OF ty_su24,
           BEGIN OF ty_app,
             service_binding TYPE string,
             launchpad_app   TYPE ty_launchpad_app,
             su24            TYPE ty_su24,
           END OF ty_app,
           BEGIN OF ty_job_catalog,
             job_catalog TYPE string,
             su24        TYPE ty_su24,
           END OF ty_job_catalog,
           BEGIN OF ty_descriptor,
             schema_version      TYPE i,
             root_package        TYPE string,
             templates           TYPE ty_pair,
             fiori_auth_content  TYPE ty_pair,   " packages for Fiori and authorization content
             manual_content      TYPE ty_pair,   " earlier name of fioriAuthContent (still read)
             packages            TYPE STANDARD TABLE OF ty_package WITH EMPTY KEY,
             repositories        TYPE STANDARD TABLE OF ty_repository WITH EMPTY KEY,
             launchpad           TYPE ty_launchpad,
             apps                TYPE STANDARD TABLE OF ty_app WITH EMPTY KEY,
             job_catalogs        TYPE STANDARD TABLE OF ty_job_catalog WITH EMPTY KEY,
           END OF ty_descriptor.

    CLASS-DATA gs        TYPE ty_descriptor READ-ONLY.
    CLASS-DATA gv_error  TYPE string READ-ONLY.
    CLASS-DATA gv_source TYPE string READ-ONLY.   " raw URL or P_DESC

    "! Reads and checks the descriptor: JSON from I_JSON, else via HTTPS from the repository I_URL
    CLASS-METHODS load IMPORTING i_url TYPE csequence i_json TYPE string RETURNING VALUE(r) TYPE abap_bool.
    "! https://github.com/owner/repo -> raw URL of installer/installation-descriptor.json (branch main);
    "! a URL ending with .json is taken as it is
    CLASS-METHODS raw_url IMPORTING i_url TYPE csequence RETURNING VALUE(r) TYPE string.
    "! abapCloud -> '5', standardAbap -> ' ' (TDEVC-PACKAGE_KIND)
    CLASS-METHODS package_kind IMPORTING i_language_version TYPE csequence RETURNING VALUE(r) TYPE char1.
    "! A text file via HTTPS (descriptor, source of the app deployer)
    CLASS-METHODS fetch IMPORTING i_url TYPE string EXPORTING e_json TYPE string e_error TYPE string.
    "! A file of installer/ via the abapGit API (when HTTPS to raw.githubusercontent.com is not possible)
    CLASS-METHODS fetch_abapgit IMPORTING i_repo   TYPE string
                                          i_branch TYPE string DEFAULT `main`
                                          i_file   TYPE string DEFAULT `installation-descriptor.json`
                                EXPORTING e_json   TYPE string
                                          e_error  TYPE string.
    TYPES: BEGIN OF ty_git_file,
             path     TYPE string,
             filename TYPE string,
             data     TYPE xstring,
           END OF ty_git_file,
           tt_git_file TYPE STANDARD TABLE OF ty_git_file WITH EMPTY KEY.
    "! All files of a branch via the abapGit API (reads only, changes nothing)
    CLASS-METHODS fetch_abapgit_files IMPORTING i_repo   TYPE string
                                                i_branch TYPE string DEFAULT `main`
                                      EXPORTING et_files TYPE tt_git_file
                                                e_error  TYPE string.
ENDCLASS.


CLASS lcl_descriptor IMPLEMENTATION.

  METHOD load.
    CLEAR: gs, gv_error, gv_source.
    DATA(lv_json) = i_json.
    IF lv_json IS INITIAL.
      gv_source = raw_url( i_url ).
      IF gv_source IS INITIAL.
        gv_error = |Repository URL '{ i_url }' is not a GitHub repository (https://github.com/<owner>/<repository>)|.
        RETURN.
      ENDIF.
      GET TIME STAMP FIELD DATA(lv_now).
      fetch( EXPORTING i_url = |{ gv_source }{ COND string( WHEN gv_source CS '?' THEN `&` ELSE `?` ) }t={ lv_now }|
             IMPORTING e_json = lv_json e_error = gv_error ).
      " not readable (e.g. the SSL setup does not trust raw.githubusercontent.com): through abapGit,
      " which reads the repository from github.com like for every pull
      IF gv_error IS NOT INITIAL AND to_lower( condense( CONV string( i_url ) ) ) NP '*.json'.
        fetch_abapgit( EXPORTING i_repo  = condense( CONV string( i_url ) )
                       IMPORTING e_json  = lv_json
                                 e_error = DATA(lv_git_error) ).
        IF lv_git_error IS INITIAL.
          CLEAR gv_error.
          gv_source = |{ condense( CONV string( i_url ) ) } (abapGit, branch main)|.
        ELSE.
          " the abapGit reason first: the HTTPS text is long and a finding keeps 255 characters
          gv_error = |Installation descriptor via abapGit not read: { lv_git_error } / via HTTPS: { gv_error }|.
        ENDIF.
      ENDIF.
      IF gv_error IS NOT INITIAL.
        RETURN.
      ENDIF.
    ELSE.
      gv_source = `P_DESC (JSON)`.
    ENDIF.
    TRY.
        /ui2/cl_json=>deserialize( EXPORTING json        = lv_json
                                             pretty_name = /ui2/cl_json=>pretty_mode-camel_case
                                   CHANGING  data        = gs ).
      CATCH cx_root INTO DATA(lx_json).
        gv_error = |Installation descriptor { gv_source } is no valid JSON: { lx_json->get_text( ) }|.
        RETURN.
    ENDTRY.
    IF gs-schema_version <> 1.
      gv_error = |Installation descriptor { gv_source }: schemaVersion { gs-schema_version } not supported (expected 1)|.
    ELSEIF gs-root_package IS INITIAL OR gs-repositories IS INITIAL.
      gv_error = |Installation descriptor { gv_source }: rootPackage or repositories missing|.
    ENDIF.
    IF gv_error IS NOT INITIAL.
      CLEAR gs.
      RETURN.
    ENDIF.
    " package names in upper case, as in TDEVC
    gs-root_package = to_upper( condense( gs-root_package ) ).
    gs-templates-abap_cloud         = to_upper( condense( gs-templates-abap_cloud ) ).
    gs-templates-standard_abap      = to_upper( condense( gs-templates-standard_abap ) ).
    IF gs-fiori_auth_content IS INITIAL.
      gs-fiori_auth_content = gs-manual_content.   " descriptors written before the rename
    ENDIF.
    CLEAR gs-manual_content.
    gs-fiori_auth_content-abap_cloud    = to_upper( condense( gs-fiori_auth_content-abap_cloud ) ).
    gs-fiori_auth_content-standard_abap = to_upper( condense( gs-fiori_auth_content-standard_abap ) ).
    LOOP AT gs-packages ASSIGNING FIELD-SYMBOL(<ls_package>).
      <ls_package>-name   = to_upper( condense( <ls_package>-name ) ).
      <ls_package>-parent = to_upper( condense( <ls_package>-parent ) ).
    ENDLOOP.
    LOOP AT gs-repositories ASSIGNING FIELD-SYMBOL(<ls_repo>).
      <ls_repo>-package = to_upper( condense( <ls_repo>-package ) ).
    ENDLOOP.
    LOOP AT gs-apps ASSIGNING FIELD-SYMBOL(<ls_app>).
      <ls_app>-service_binding = to_upper( condense( <ls_app>-service_binding ) ).
    ENDLOOP.
    LOOP AT gs-job_catalogs ASSIGNING FIELD-SYMBOL(<ls_job>).
      <ls_job>-job_catalog = to_upper( condense( <ls_job>-job_catalog ) ).
    ENDLOOP.
    r = abap_true.
  ENDMETHOD.


  METHOD raw_url.
    DATA(lv_url) = condense( CONV string( i_url ) ).
    IF to_lower( lv_url ) CP '*.json'.
      r = lv_url.
      RETURN.
    ENDIF.
    FIND PCRE `^https://github\.com/([^/]+)/([^/]+?)(\.git)?/?$` IN lv_url IGNORING CASE
      SUBMATCHES DATA(lv_owner) DATA(lv_repo).
    IF sy-subrc = 0.
      r = |https://raw.githubusercontent.com/{ lv_owner }/{ lv_repo }/main/installer/installation-descriptor.json|.
    ENDIF.
  ENDMETHOD.


  METHOD package_kind.
    r = COND #( WHEN to_lower( i_language_version ) = `standardabap` THEN space ELSE '5' ).
  ENDMETHOD.


  METHOD fetch.
    DATA lo_client  TYPE REF TO if_http_client.
    DATA lv_code    TYPE i.
    DATA lv_reason  TYPE string.
    DATA lv_message TYPE string.
    CLEAR: e_json, e_error.
    cl_http_client=>create_by_url( EXPORTING  url    = i_url
                                   IMPORTING  client = lo_client
                                   EXCEPTIONS OTHERS = 1 ).
    IF sy-subrc <> 0 OR lo_client IS NOT BOUND.
      e_error = |HTTP client for { i_url } not created (rc { sy-subrc })|.
      RETURN.
    ENDIF.
    lo_client->request->set_method( 'GET' ).
    " raw.githubusercontent.com caches a file for some minutes: right after a push the old descriptor
    " came back. A query parameter per call and no-cache ask the CDN for the current version
    lo_client->request->set_header_field( name = 'Cache-Control' value = 'no-cache' ).
    lo_client->request->set_header_field( name = 'Pragma'        value = 'no-cache' ).
    lo_client->send( EXCEPTIONS OTHERS = 1 ).
    IF sy-subrc = 0.
      lo_client->receive( EXCEPTIONS OTHERS = 1 ).
    ENDIF.
    IF sy-subrc <> 0.
      lo_client->get_last_error( IMPORTING message = lv_message ).
      e_error = |Installation descriptor not read from { i_url }: { lv_message } (SSL client certificates as | &&
                |for abapGit, STRUST)|.
      lo_client->close( EXCEPTIONS OTHERS = 1 ).
      RETURN.
    ENDIF.
    lo_client->response->get_status( IMPORTING code = lv_code reason = lv_reason ).
    e_json = lo_client->response->get_cdata( ).
    lo_client->close( EXCEPTIONS OTHERS = 1 ).
    IF lv_code <> 200.
      e_error = |Installation descriptor not found: HTTP { lv_code } { lv_reason } for { i_url } - the repository | &&
                |needs installer/installation-descriptor.json on branch main (private repository: SM59 | &&
                |destination with a GitHub token in P_GITDST)|.
      CLEAR e_json.
    ENDIF.
  ENDMETHOD.


  METHOD fetch_abapgit.
    " a file of installer/ in branch I_BRANCH
    CLEAR: e_json, e_error.
    fetch_abapgit_files( EXPORTING i_repo = i_repo i_branch = i_branch
                         IMPORTING et_files = DATA(lt_files) e_error = e_error ).
    CHECK e_error IS INITIAL.
    READ TABLE lt_files INTO DATA(ls_file) WITH KEY path = `/installer/` filename = i_file.
    IF sy-subrc = 0.
      e_json = cl_abap_codepage=>convert_from( ls_file-data ).
    ELSE.
      e_error = |installer/{ i_file } not in { i_repo } (branch { i_branch })|.
    ENDIF.
  ENDMETHOD.


  METHOD fetch_abapgit_files.
    " abapGit API (ZCL_ABAPGIT_GIT_PORCELAIN=>PULL_BY_BRANCH), called dynamically: the kit has no
    " static dependency on abapGit. Reads the files of the branch without changing anything
    DATA lr_result TYPE REF TO data.
    DATA(lv_branch) = |refs/heads/{ i_branch }|.
    DATA lv_repo   TYPE string.
    FIELD-SYMBOLS: <ls_result> TYPE any,
                   <lt_files>  TYPE ANY TABLE,
                   <ls_file>   TYPE any,
                   <lv_path>   TYPE any,
                   <lv_name>   TYPE any,
                   <lv_data>   TYPE xstring.
    CLEAR: et_files, e_error.
    lv_repo = i_repo.
    TRY.
        CREATE DATA lr_result TYPE ('ZCL_ABAPGIT_GIT_PORCELAIN=>TY_PULL_RESULT').
        ASSIGN lr_result->* TO <ls_result>.
        DATA(lt_parameters) = VALUE abap_parmbind_tab(
          ( name = 'IV_URL'         kind = cl_abap_objectdescr=>exporting value = REF #( lv_repo ) )
          ( name = 'IV_BRANCH_NAME' kind = cl_abap_objectdescr=>exporting value = REF #( lv_branch ) )
          ( name = 'RS_RESULT'      kind = cl_abap_objectdescr=>receiving value = lr_result ) ).
        CALL METHOD ('ZCL_ABAPGIT_GIT_PORCELAIN')=>('PULL_BY_BRANCH') PARAMETER-TABLE lt_parameters.
        ASSIGN COMPONENT 'FILES' OF STRUCTURE <ls_result> TO <lt_files>.
        IF sy-subrc = 0.
          LOOP AT <lt_files> ASSIGNING <ls_file>.
            ASSIGN COMPONENT 'PATH' OF STRUCTURE <ls_file> TO <lv_path>.
            CHECK sy-subrc = 0.
            ASSIGN COMPONENT 'FILENAME' OF STRUCTURE <ls_file> TO <lv_name>.
            CHECK sy-subrc = 0.
            ASSIGN COMPONENT 'DATA' OF STRUCTURE <ls_file> TO <lv_data>.
            CHECK sy-subrc = 0.
            APPEND VALUE #( path = <lv_path> filename = <lv_name> data = <lv_data> ) TO et_files.
          ENDLOOP.
        ENDIF.
      CATCH cx_root INTO DATA(lx_git).
        e_error = |{ lx_git->get_text( ) } (abapGit developer version needed)|.
    ENDTRY.
  ENDMETHOD.

ENDCLASS.


" ABAP Unit results of one run (VERIFY_UNIT): number of test methods and failures, first texts
CLASS lcl_aunit_listener DEFINITION FINAL.
  PUBLIC SECTION.
    INTERFACES if_aunit_listener.
    DATA mv_methods  TYPE i READ-ONLY.
    DATA mv_failures TYPE i READ-ONLY.
    " severity low: skipped (prerequisite missing, e.g. a feature of a newer release) or tolerable
    DATA mv_skipped  TYPE i READ-ONLY.
    DATA mt_texts    TYPE string_table READ-ONLY.
  PRIVATE SECTION.
    DATA mv_class  TYPE string.
    DATA mv_method TYPE string.
    METHODS add_failure IMPORTING i_failure TYPE REF TO if_aunit_info_failure.
ENDCLASS.


CLASS lcl_aunit_listener IMPLEMENTATION.
  METHOD if_aunit_listener~task_start.
  ENDMETHOD.
  METHOD if_aunit_listener~task_end.
  ENDMETHOD.
  METHOD if_aunit_listener~class_start.
    mv_class = info->name.
  ENDMETHOD.
  METHOD if_aunit_listener~class_end.
  ENDMETHOD.
  METHOD if_aunit_listener~method_start.
    mv_method = info->name.
    mv_methods += 1.
  ENDMETHOD.
  METHOD if_aunit_listener~method_end.
  ENDMETHOD.
  METHOD if_aunit_listener~assert_failure.
    add_failure( failure ).
  ENDMETHOD.
  METHOD if_aunit_listener~warning.
  ENDMETHOD.
  METHOD if_aunit_listener~cx_failure.
    add_failure( failure ).
  ENDMETHOD.
  METHOD if_aunit_listener~rt_failure.
    add_failure( failure ).
  ENDMETHOD.
  METHOD if_aunit_listener~program_start.
  ENDMETHOD.
  METHOD if_aunit_listener~program_end.
  ENDMETHOD.
  METHOD if_aunit_listener~execution_event.
  ENDMETHOD.
  METHOD add_failure.
    IF i_failure->get_level( ) = '0'.    " IF_ABAP_UNIT_CONSTANT=>SEVERITY-LOW
      mv_skipped += 1.
      RETURN.
    ENDIF.
    mv_failures += 1.
    CHECK lines( mt_texts ) < 3.
    DATA(ls_header) = i_failure->get_header_description( ).
    APPEND |{ mv_class }->{ mv_method }: { concat_lines_of( table = ls_header-params sep = ` ` ) }| TO mt_texts.
  ENDMETHOD.
ENDCLASS.


CLASS lcl_kit DEFINITION FINAL.
  PUBLIC SECTION.
    TYPES: BEGIN OF ty_issue,
             prio     TYPE i,
             status   TYPE c LENGTH 4,
             kind     TYPE c LENGTH 12,
             category TYPE c LENGTH 14,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             devclass TYPE devclass,
             info     TYPE c LENGTH 255,
             action   TYPE c LENGTH 30,
             result   TYPE c LENGTH 255,
             risk     TYPE c LENGTH 8,      " SAFE / CRITICAL (only with an action)
             explain  TYPE string,          " what, transport, long-term effect, reversible
           END OF ty_issue,
           tt_issue TYPE STANDARD TABLE OF ty_issue WITH EMPTY KEY.

    CLASS-METHODS set_texts.
    " selection screen: defaults from the installation descriptor, fields of the mode, F1, request check
    CLASS-METHODS apply_defaults IMPORTING i_proposals TYPE abap_bool.
    CLASS-METHODS screen_output.
    CLASS-METHODS screen_check.
    CLASS-METHODS screen_repo_state IMPORTING i_package TYPE devclass
                                    EXPORTING e_exists  TYPE abap_bool
                                              e_objects TYPE i.
    CLASS-METHODS confirm_uninstall.
    CLASS-METHODS show_help IMPORTING i_field TYPE csequence.
    METHODS run.
    " one run per system: lock E_TABLE on the report name (empty = locked, else the holder)
    METHODS lock_run RETURNING VALUE(r) TYPE string.
    METHODS unlock_run.

  PRIVATE SECTION.
    TYPES: BEGIN OF ty_primary,
             object TYPE trobjtype,
             table  TYPE tabname,
             field  TYPE fieldname,
           END OF ty_primary,
           tt_primary TYPE STANDARD TABLE OF ty_primary WITH EMPTY KEY,
           BEGIN OF ty_tadir,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             devclass TYPE devclass,
           END OF ty_tadir,
           tt_tadir   TYPE SORTED TABLE OF ty_tadir WITH UNIQUE KEY object obj_name,
           tt_names   TYPE STANDARD TABLE OF sobj_name WITH EMPTY KEY,
           BEGIN OF ty_pkg,
             dlvunit      TYPE tdevc-dlvunit,
             package_kind TYPE tdevc-package_kind,
             pdevclass    TYPE tdevc-pdevclass,
           END OF ty_pkg,
           BEGIN OF ty_expected,
             devclass TYPE devclass,
             parentcl TYPE devclass,
             text_en  TYPE as4text,
             text_de  TYPE as4text,
           END OF ty_expected,
           tt_expected TYPE STANDARD TABLE OF ty_expected WITH EMPTY KEY,
           " short text of a package in package.devc.xml of its repository
           BEGIN OF ty_repo_text,
             devclass TYPE devclass,
             ctext    TYPE as4text,
           END OF ty_repo_text,
           tt_repo_text TYPE SORTED TABLE OF ty_repo_text WITH UNIQUE KEY devclass,
           " rows of the run log (tables ZAIK_RUN and ZAIK_RUN_ITEM, written dynamically)
           BEGIN OF ty_run,
             run_id      TYPE sysuuid_x16,
             parent_id   TYPE sysuuid_x16,
             system_id   TYPE sysysid,
             repo_url    TYPE c LENGTH 132,
             run_mode    TYPE c LENGTH 10,
             stage       TYPE c LENGTH 3,
             test_run    TYPE c LENGTH 1,
             started_at  TYPE timestampl,
             finished_at TYPE timestampl,
             verdict     TYPE c LENGTH 1,
             errors      TYPE i,
             warnings    TYPE i,
             open_steps  TYPE i,
             summary     TYPE c LENGTH 255,
             run_user    TYPE xubname,
             job_name    TYPE btcjob,
             job_count   TYPE btcjobcnt,
             trkorr      TYPE trkorr,
           END OF ty_run,
           BEGIN OF ty_run_item,
             run_id   TYPE sysuuid_x16,
             line_no  TYPE i,
             prio     TYPE i,
             status   TYPE c LENGTH 10,
             kind     TYPE c LENGTH 12,
             category TYPE c LENGTH 14,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             devclass TYPE devclass,
             info     TYPE c LENGTH 255,
             action   TYPE c LENGTH 30,
             result_text TYPE c LENGTH 255,
             risk     TYPE c LENGTH 8,
           END OF ty_run_item,
           BEGIN OF ty_repo,
             step     TYPE i,
             name     TYPE string,
             selected TYPE abap_bool,
             depends  TYPE string_table,
             url      TYPE string,
             package  TYPE devclass,
             optional TYPE abap_bool,
             text     TYPE string,
           END OF ty_repo,
           tt_repo     TYPE STANDARD TABLE OF ty_repo WITH EMPTY KEY,
           tt_inactive TYPE STANDARD TABLE OF dwinactiv WITH EMPTY KEY,
           tt_devclass TYPE STANDARD TABLE OF devclass WITH EMPTY KEY,
           " content beyond abapGit: launchpad catalogs (installation descriptor), apps and SU24 values
           " (installation descriptor, keys apps and jobCatalogs)
           BEGIN OF ty_c_text,
             langu    TYPE string,
             title    TYPE string,
             subtitle TYPE string,
           END OF ty_c_text,
           tt_c_text TYPE STANDARD TABLE OF ty_c_text WITH EMPTY KEY,
           BEGIN OF ty_c_catalog,
             id     TYPE string,
             titles TYPE tt_c_text,
           END OF ty_c_catalog,
           BEGIN OF ty_c_app,
             catalog         TYPE string,
             semantic_object TYPE string,
             action          TYPE string,
             ui5_app_id      TYPE string,
             bsp             TYPE string,
             texts           TYPE tt_c_text,
           END OF ty_c_app,
           BEGIN OF ty_c_field,
             field  TYPE string,
             values TYPE string_table,
           END OF ty_c_field,
           tt_c_field TYPE STANDARD TABLE OF ty_c_field WITH EMPTY KEY,
           BEGIN OF ty_c_auth,
             object TYPE string,
             okflag TYPE string,
             fields TYPE tt_c_field,
           END OF ty_c_auth,
           tt_c_auth TYPE STANDARD TABLE OF ty_c_auth WITH EMPTY KEY,
           BEGIN OF ty_c_su24,
             object         TYPE string,
             name           TYPE string,
             authorizations TYPE tt_c_auth,
           END OF ty_c_su24,
           BEGIN OF ty_content,
             catalogs TYPE STANDARD TABLE OF ty_c_catalog WITH EMPTY KEY,
             apps     TYPE STANDARD TABLE OF ty_c_app WITH EMPTY KEY,
             su24     TYPE STANDARD TABLE OF ty_c_su24 WITH EMPTY KEY,
           END OF ty_content,
           " deployment data of one object (installation descriptor: apps - launchpad app and SU24,
           " jobCatalogs - SU24), taken over by component names
           BEGIN OF ty_c_descriptor,
             launchpad_app TYPE ty_c_app,
             su24          TYPE ty_c_su24,
           END OF ty_c_descriptor,
           " deployment data of one service binding or job catalog of the installation
           BEGIN OF ty_c_object,
             object     TYPE trobjtype,
             obj_name   TYPE sobj_name,
             devclass   TYPE devclass,
             descriptor TYPE ty_c_descriptor,
           END OF ty_c_object,
           " choice in a selection popup (repositories, steps)
           BEGIN OF ty_choice,
             sel  TYPE c LENGTH 1,
             name TYPE c LENGTH 30,
             kind TYPE c LENGTH 12,
             info TYPE c LENGTH 250,
           END OF ty_choice,
           tt_choice TYPE STANDARD TABLE OF ty_choice WITH EMPTY KEY,
           ty_category TYPE c LENGTH 14.

    CONSTANTS: c_git     TYPE string VALUE `Git problem`,
               c_install TYPE string VALUE `Installation`,
               c_uninst  TYPE string VALUE `Uninstall`,
               c_struct  TYPE string VALUE `Package`,
               c_follow  TYPE string VALUE `Follow-up`,
               c_tool    TYPE string VALUE `Tool`,
               " package of the former BAdI contract (enhancement spot ZAIK_DEPLOYMENT_DESCRIPTORS,
               " interfaces ZIF_AIK_*) that earlier kit versions installed - removed by UNINST_AIK
               c_aik_package TYPE devclass VALUE 'ZAIK',
               c_aik_spot    TYPE enhspotname VALUE 'ZAIK_DEPLOYMENT_DESCRIPTORS',
               c_memory  TYPE c LENGTH 30 VALUE 'ZAIK_INSTALL_AND_REPAIR',
               c_open    TYPE c LENGTH 4 VALUE '@5C@',
               c_done    TYPE c LENGTH 4 VALUE '@5B@',
               c_tested  TYPE c LENGTH 4 VALUE '@5D@',
               c_failed  TYPE c LENGTH 4 VALUE '@03@',    " repair failed: set by FAIL( ), never read from the result text
               c_hint    TYPE c LENGTH 4 VALUE '@0S@',    " information, nothing to do
               c_ok      TYPE c LENGTH 4 VALUE '@01@',    " checked and fine (a hint without anything to do)
               c_warn    TYPE c LENGTH 4 VALUE '@AH@',    " works, but a function fails until someone acts (outside the kit)
               c_green   TYPE c LENGTH 4 VALUE '@08@',    " summary: nothing open, no error
               c_yellow  TYPE c LENGTH 4 VALUE '@09@',    " summary: steps open or need an explicit go
               c_red     TYPE c LENGTH 4 VALUE '@0A@'.    " summary: errors
    " result prefix of an error of an earlier round whose finding the last round no longer has
    CONSTANTS c_resolved TYPE string VALUE `Resolved in a later round - was:`.

    " list row: finding plus cell colors (the findings table itself stays the contract for callers)
    TYPES: BEGIN OF ty_row.
             INCLUDE TYPE ty_issue.
    TYPES:   t_color TYPE lvc_t_scol,
           END OF ty_row.

    DATA mt_issues   TYPE tt_issue.
    DATA mt_rows     TYPE STANDARD TABLE OF ty_row WITH EMPTY KEY.
    DATA mv_verdict  TYPE string.
    " counts of the summary row for the run log (ZAIK_RUN): verdict G/Y/R
    DATA mv_light    TYPE c LENGTH 1.
    DATA mv_errors   TYPE i.
    DATA mv_warnings TYPE i.
    DATA mv_open     TYPE i.
    DATA mo_alv      TYPE REF TO cl_salv_table.
    " single abapGit messages (LOG_DETAIL): saved with the run, not in the list - double-click the summary row
    DATA mt_log_details TYPE tt_issue.
    DATA mr_packages TYPE RANGE OF devclass.
    DATA mv_pool       TYPE program.
    DATA mv_pool_error TYPE string.
    DATA mv_critical   TYPE abap_bool.   " a critical repair with go is running
    DATA mv_failed     TYPE abap_bool.   " a repair of the running FIX( ) failed (set by FAIL( ))
    DATA ms_content       TYPE ty_content.
    DATA mv_content_read  TYPE abap_bool.
    DATA mv_content_error TYPE string.
    DATA mv_content_sources TYPE string.
    " deployment data of the whole installation, read once per run (before anything is deleted)
    DATA mt_descriptors    TYPE STANDARD TABLE OF ty_c_object WITH EMPTY KEY.
    DATA mv_desc_read      TYPE abap_bool.
    " selected repositories (names in upper case)
    DATA mt_repo_sel TYPE string_table.
    " execution: SAFE steps (dialog, P_SAFE, P_FORCE), explicit go for CRITICAL categories (S_GO,
    " P_FORCE, click on the row)
    DATA mv_safe     TYPE abap_bool.
    DATA mr_go       TYPE RANGE OF ty_category.
    DATA mv_executed TYPE abap_bool.
    " subpackages a pull could not create without change recording: "package|repository package"
    DATA mt_record_pkgs TYPE string_table.
    " a pull or purge ran: service groups may be new, the gateway hub cache is outdated
    DATA mv_gw_cache TYPE abap_bool.

    METHODS detect.
    METHODS fix_all.
    METHODS count_status IMPORTING i_status TYPE csequence i_open_only TYPE abap_bool DEFAULT abap_false
                         RETURNING VALUE(r) TYPE i.
    METHODS resolve_packages.
    METHODS root_tree RETURNING VALUE(rt) TYPE tt_devclass.
    METHODS subtree IMPORTING i_root TYPE devclass RETURNING VALUE(rt) TYPE tt_devclass.
    " release-dependent packages (suffix _YYYY) and transport routes
    METHODS system_release RETURNING VALUE(r) TYPE i.
    METHODS required_release IMPORTING i_devclass TYPE devclass RETURNING VALUE(r) TYPE i.
    METHODS release_packages IMPORTING i_root TYPE devclass RETURNING VALUE(rt) TYPE string_table.
    METHODS release_tree RETURNING VALUE(rt) TYPE tt_devclass.
    METHODS transport_mix IMPORTING i_root TYPE devclass RETURNING VALUE(r) TYPE string.
    METHODS exclude_release_remote IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                                   RETURNING VALUE(r) TYPE string.
    METHODS exclude_release IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                            RETURNING VALUE(r) TYPE string.
    METHODS release_content IMPORTING i_package TYPE devclass RETURNING VALUE(rt) TYPE string_table.
    METHODS delete_release_content IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                                   RETURNING VALUE(r) TYPE string.
    METHODS record_objects IMPORTING it_objects TYPE tt_inactive RETURNING VALUE(r) TYPE string.
    METHODS remove_ghosts IMPORTING i_package TYPE devclass RETURNING VALUE(r) TYPE i.
    METHODS delete_unused_otr IMPORTING i_package TYPE devclass i_long TYPE abap_bool.
    METHODS in_set IMPORTING i_name TYPE csequence i_devclass TYPE devclass OPTIONAL
                   RETURNING VALUE(r) TYPE abap_bool.
    METHODS select_tadir IMPORTING i_object TYPE trobjtype
                         RETURNING VALUE(rt) TYPE tt_tadir.
    METHODS primary_tables RETURNING VALUE(rt) TYPE tt_primary.
    METHODS object_exists IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name
                                    i_table  TYPE tabname   i_field TYPE fieldname
                          RETURNING VALUE(r) TYPE abap_bool.
    METHODS tadir_exists IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name
                         RETURNING VALUE(r) TYPE abap_bool.
    METHODS table_names IMPORTING i_table TYPE tabname i_field TYPE fieldname i_extra TYPE string OPTIONAL
                        RETURNING VALUE(rt) TYPE tt_names.
    METHODS has_blocking RETURNING VALUE(r) TYPE abap_bool.
    METHODS check_root.
    METHODS find_fac_missing.
    METHODS add IMPORTING i_prio     TYPE i DEFAULT 3
                          i_kind     TYPE string
                          i_category TYPE csequence
                          i_object   TYPE trobjtype
                          i_name     TYPE sobj_name
                          i_devclass TYPE devclass OPTIONAL
                          i_info     TYPE csequence
                          i_action   TYPE csequence OPTIONAL
                          i_ok       TYPE abap_bool DEFAULT abap_false
                          i_warn     TYPE abap_bool DEFAULT abap_false.

    " git problems
    METHODS find_orphan_tadir.
    METHODS find_drafts_without_tadir.
    METHODS find_no_package.
    METHODS find_language_dash.
    METHODS find_worklist.
    METHODS find_g4ba_without_hash.
    METHODS find_orphan_locks.
    " follow-up tasks and tool
    METHODS find_srvb_without_g4ba.
    METHODS find_g4ba_not_published.
    METHODS find_su24_empty.
    METHODS find_app_auth.
    " content from the installation descriptor (keys apps, jobCatalogs): launchpad and SU24
    METHODS read_descriptors.
    METHODS content_root RETURNING VALUE(r) TYPE devclass.
    " package ZAIK of earlier kit versions (former BAdI contract): users outside ZAIK, removal
    METHODS find_aik_package.
    METHODS aik_users RETURNING VALUE(rt) TYPE string_table.
    METHODS uninstall_aik IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS content RETURNING VALUE(rs) TYPE ty_content.
    METHODS content_of IMPORTING i_root     TYPE devclass
                       EXPORTING es_content TYPE ty_content
                                 e_sources  TYPE string
                                 e_error    TYPE string.
    " uninstall: launchpad content and SU24 values of a repository, before its purge
    METHODS lp_leftovers IMPORTING i_package TYPE devclass RETURNING VALUE(r) TYPE string.
    " SU24 applications (USOBHASH name) of the content of a package tree that have SU24 values
    METHODS su24_leftovers IMPORTING i_package TYPE devclass RETURNING VALUE(rt) TYPE usobkey_t.
    " authorization objects (and their fields) of a package tree that roles or SU24 values still use
    METHODS auth_in_use IMPORTING i_package TYPE devclass
                        EXPORTING et_objects TYPE string_table
                                  e_users    TYPE string.
    METHODS delete_lp IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    " uninstall: scheduled jobs and application logs of a repository, before its purge
    TYPES: BEGIN OF ty_tree_job,
             jobname  TYPE btcjob,
             jobcount TYPE btcjobcnt,
             status   TYPE btcstatus,
             apj      TYPE abap_bool,
           END OF ty_tree_job,
           tt_tree_job   TYPE STANDARD TABLE OF ty_tree_job WITH EMPTY KEY,
           tt_log_object TYPE RANGE OF balobj_d.
    METHODS tree_jobs IMPORTING i_package TYPE devclass RETURNING VALUE(rt) TYPE tt_tree_job.
    METHODS tree_log_objects IMPORTING i_package TYPE devclass RETURNING VALUE(rt) TYPE tt_log_object.
    METHODS delete_jobs IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS delete_app_logs IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS find_content.
    METHODS refresh_caches RETURNING VALUE(r) TYPE string.
    METHODS catalog_references IMPORTING i_catalog TYPE string i_broken TYPE abap_bool
                               RETURNING VALUE(r) TYPE string.
    " app deployer (report ZAIK_APP_DEPLOYER in the kit's package $ZAIK): checks, creates and deletes launchpad
    " catalogs, launchpad apps and SU24 values; the kit passes the content as JSON and reads its findings
    TYPES: BEGIN OF ty_d_row,           " same structure as LCL_DEPLOYER=>TY_ROW of the deployer
             category TYPE c LENGTH 14,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             info     TYPE string,
             action   TYPE string,
             follow   TYPE abap_bool,
             result   TYPE string,
             failed   TYPE abap_bool,   " the action failed (explicit, not read from RESULT)
           END OF ty_d_row,
           tt_d_row  TYPE STANDARD TABLE OF ty_d_row WITH EMPTY KEY,
           ty_d_line TYPE c LENGTH 255,
           tt_d_line TYPE STANDARD TABLE OF ty_d_line WITH EMPTY KEY.
    CONSTANTS: c_deployer TYPE c LENGTH 17 VALUE 'ZAIK_APP_DEPLOYER',
               c_kit      TYPE c LENGTH 23 VALUE 'ZAIK_INSTALL_AND_REPAIR',
               c_kit_repo TYPE string VALUE `https://github.com/brandeis-consulting/abap-installation-kit`,
               c_kit_url  TYPE string
                 VALUE `https://raw.githubusercontent.com/brandeis-consulting/abap-installation-kit/main/installer/zaik_install_and_repair.abap`,
               c_run_tab  TYPE tabname VALUE 'ZAIK_RUN',
               c_item_tab TYPE tabname VALUE 'ZAIK_RUN_ITEM',
               " abapGit calls exactly this class as its user exit (one per system)
               c_git_exit TYPE seoclsname VALUE 'ZCL_ABAPGIT_USER_EXIT'.
    DATA mt_kit_src   TYPE tt_d_line.
    DATA mv_kit_read  TYPE abap_bool.
    " this report was replaced by the version on GitHub in this run: the old code still runs - stop
    DATA mv_kit_replaced TYPE abap_bool.
    DATA mv_kit_error TYPE string.
    DATA mv_started   TYPE timestampl.
    DATA mv_run_id    TYPE sysuuid_x16.
    METHODS deployer IMPORTING is_content TYPE ty_content
                               i_uninst   TYPE abap_bool DEFAULT abap_false
                               i_item     TYPE string OPTIONAL
                               i_test     TYPE abap_bool
                     EXPORTING et_rows    TYPE tt_d_row
                               e_error    TYPE string.
    METHODS deployer_item IMPORTING i_category TYPE csequence i_object TYPE trobjtype i_name TYPE sobj_name
                                    i_test TYPE abap_bool
                          RETURNING VALUE(r) TYPE string.
    METHODS find_deployer IMPORTING i_kind TYPE string.
    " the kit itself: this report against GitHub, its package P_KITPKG (abapGit repository P_KITURL)
    METHODS kit_state RETURNING VALUE(r) TYPE string.
    METHODS replace_kit IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS kit_url RETURNING VALUE(r) TYPE string.
    METHODS find_kit.
    METHODS kit_package_state RETURNING VALUE(r) TYPE string.
    METHODS update_kit_package IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS exception_text IMPORTING ix TYPE REF TO cx_root RETURNING VALUE(r) TYPE string.
    METHODS user_has IMPORTING i_user   TYPE xubname
                               i_object TYPE ust12-objct
                               i_field1 TYPE ust12-field OPTIONAL
                               i_value1 TYPE ust12-von   OPTIONAL
                               i_field2 TYPE ust12-field OPTIONAL
                               i_value2 TYPE ust12-von   OPTIONAL
                     RETURNING VALUE(r) TYPE abap_bool.
    METHODS find_to_worklist.
    METHODS find_user_mail.
    " package structure and attributes
    METHODS find_missing_packages.
    METHODS find_package_attributes.
    METHODS find_fiori_auth.
    METHODS find_obsolete_packages.
    " packages the installation asks for: root, descriptor (incl. derived ones), repository trees
    METHODS known_packages RETURNING VALUE(rt) TYPE tt_devclass.
    " package for Fiori and authorization content of the language version of the given package
    METHODS fac_target IMPORTING i_devclass TYPE devclass RETURNING VALUE(r) TYPE devclass.
    METHODS move_object IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_target TYPE devclass
                                  i_test   TYPE abap_bool
                        RETURNING VALUE(r) TYPE string.
    METHODS expected_packages RETURNING VALUE(rt) TYPE tt_expected.
    METHODS package_exists IMPORTING i_devclass TYPE devclass RETURNING VALUE(r) TYPE abap_bool.
    " ABAP language version by the installation descriptor ('5' ABAP Cloud, ' ' Standard ABAP)
    METHODS language_of IMPORTING i_devclass TYPE devclass RETURNING VALUE(r) TYPE char1.
    METHODS is_standard IMPORTING i_devclass TYPE devclass RETURNING VALUE(r) TYPE abap_bool.
    METHODS target_attributes IMPORTING i_devclass TYPE devclass
                                        i_like     TYPE devclass OPTIONAL
                              EXPORTING e_source   TYPE string
                                        es_attr    TYPE ty_pkg.
    " change recording of the whole tree (abapGit refuses a repository mixing recording and local)
    METHODS tree_recording RETURNING VALUE(r) TYPE tdevc-korrflag.
    METHODS create_package IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                           RETURNING VALUE(r) TYPE string.
    METHODS set_package_parent IMPORTING i_name TYPE sobj_name i_parent TYPE devclass i_test TYPE abap_bool
                               RETURNING VALUE(r) TYPE string.
    METHODS find_record_packages.
    METHODS create_record_package IMPORTING i_name TYPE sobj_name i_repo TYPE devclass i_test TYPE abap_bool
                                  RETURNING VALUE(r) TYPE string.
    METHODS copy_package_attributes IMPORTING i_name   TYPE sobj_name
                                              i_test   TYPE abap_bool
                                    RETURNING VALUE(r) TYPE string.
    " short texts of the packages in the repositories (package.devc.xml), read once per run
    DATA mt_repo_texts      TYPE tt_repo_text.
    DATA mv_repo_texts_read TYPE abap_bool.
    METHODS repo_texts RETURNING VALUE(rt) TYPE tt_repo_text.
    METHODS set_package_text IMPORTING i_name   TYPE sobj_name
                                       i_test   TYPE abap_bool
                             RETURNING VALUE(r) TYPE string.
    METHODS set_package_language IMPORTING i_name   TYPE sobj_name
                                           i_test   TYPE abap_bool
                                 RETURNING VALUE(r) TYPE string.
    METHODS save_package_attributes IMPORTING i_devclass TYPE devclass
                                              is_attr    TYPE ty_pkg
                                    RETURNING VALUE(r)   TYPE string.
    METHODS record_object IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name
                          RETURNING VALUE(r) TYPE string.
    " risk and explanation per category: SAFE (official API, recorded in P_TRKORR) or CRITICAL
    " (direct table change, data loss, uninstall - only with an explicit go)
    METHODS is_critical IMPORTING i_category TYPE csequence RETURNING VALUE(r) TYPE abap_bool.
    METHODS explain IMPORTING i_category TYPE csequence RETURNING VALUE(r) TYPE string.
    METHODS may_execute IMPORTING i_category TYPE csequence RETURNING VALUE(r) TYPE abap_bool.
    " dialog: repositories from the check boxes of the screen (no popups)
    METHODS start_dialog RETURNING VALUE(r) TYPE abap_bool.
    METHODS select_repositories IMPORTING i_dialog TYPE abap_bool RETURNING VALUE(r) TYPE abap_bool.
    METHODS popup_select IMPORTING i_title TYPE csequence CHANGING ct_rows TYPE tt_choice
                         RETURNING VALUE(r) TYPE abap_bool.
    METHODS all_selected RETURNING VALUE(r) TYPE abap_bool.
    METHODS add_summary.
    " plan block at the top (read only): repositories, catalogs, apps and job catalogs with their state
    METHODS add_plan.
    " installation via the abapGit API
    METHODS repo_catalog RETURNING VALUE(rt) TYPE tt_repo.
    " the project's object names from the file lists of the registered repositories (S_PREF)
    METHODS derive_object_names.
    " check after a real installation (P_VERIFY): unit tests and ATC per repository
    METHODS verify.
    METHODS verify_unit IMPORTING is_repo TYPE ty_repo.
    METHODS verify_atc IMPORTING is_repo TYPE ty_repo.
    METHODS repo_selected RETURNING VALUE(r) TYPE abap_bool.
    METHODS abapgit_installed RETURNING VALUE(r) TYPE abap_bool.
    METHODS git_credentials EXPORTING e_user TYPE string e_token TYPE string.
    "! private repositories (P_GITDST): destination usable (GIT_DEST), abapGit exit routes to it (GIT_EXIT)
    METHODS find_git_login IMPORTING it_urls     TYPE string_table
                                     i_dest_test TYPE abap_bool DEFAULT abap_true.
    "! repository URL as the exit compares it: https://github.com/owner/name, lower case
    METHODS git_url IMPORTING i_url TYPE csequence RETURNING VALUE(r) TYPE string.
    "! repositories the kit's exit routes through the destination (loaded version of the class)
    METHODS git_exit_repos RETURNING VALUE(rt) TYPE string_table.
    METHODS git_exit_source IMPORTING it_repos TYPE string_table RETURNING VALUE(rt) TYPE string_table.
    METHODS create_git_exit IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    "! private repositories of this run (entry repository, then those of the descriptor)
    DATA mt_git_urls TYPE string_table.
    METHODS git_pool RETURNING VALUE(r) TYPE program.
    METHODS find_repositories.
    METHODS find_inactive.
    METHODS inactive_objects IMPORTING i_stale TYPE abap_bool DEFAULT abap_false
                             RETURNING VALUE(rt) TYPE tt_inactive.
    METHODS register_repo IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                          RETURNING VALUE(r) TYPE string.
    METHODS pull_repo IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                      RETURNING VALUE(r) TYPE string.
    METHODS activate_inactive IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    " uninstallation (P_UNINST): reverse catalog order, content -> packages -> abapGit registration
    METHODS detect_uninstall.
    METHODS repo_registered IMPORTING i_package TYPE devclass RETURNING VALUE(r) TYPE abap_bool.
    METHODS purge_repo IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                       RETURNING VALUE(r) TYPE string.
    METHODS delete_packages IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                            RETURNING VALUE(r) TYPE string.
    METHODS unregister_repo IMPORTING i_name TYPE sobj_name i_test TYPE abap_bool
                            RETURNING VALUE(r) TYPE string.

    METHODS fix IMPORTING i_test TYPE abap_bool CHANGING cs_issue TYPE ty_issue.
    METHODS delete_tadir IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_test TYPE abap_bool
                         RETURNING VALUE(r) TYPE string.
    METHODS find_deletion_flag.
    METHODS find_foreign_locks.
    METHODS tree_locks IMPORTING i_package TYPE devclass RETURNING VALUE(r) TYPE string.
    METHODS add_log IMPORTING i_prio     TYPE i
                              i_kind     TYPE string
                              i_category TYPE csequence
                              i_name     TYPE sobj_name
                              it_lines   TYPE string_table.
    METHODS log_summary IMPORTING it_lines TYPE string_table RETURNING VALUE(r) TYPE string.
    METHODS clear_deletion_flag IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_test TYPE abap_bool
                                RETURNING VALUE(r) TYPE string.
    METHODS delete_object_tables IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_test TYPE abap_bool
                                 RETURNING VALUE(r) TYPE string.
    METHODS delete_worklist IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_test TYPE abap_bool
                            RETURNING VALUE(r) TYPE string.
    METHODS insert_worklist IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_test TYPE abap_bool
                            RETURNING VALUE(r) TYPE string.
    METHODS move_package IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_test TYPE abap_bool
                         RETURNING VALUE(r) TYPE string.
    METHODS set_language_version IMPORTING i_object TYPE trobjtype i_name TYPE sobj_name i_test TYPE abap_bool
                                 RETURNING VALUE(r) TYPE string.
    METHODS last_message RETURNING VALUE(r) TYPE string.
    METHODS status_text IMPORTING is_issue TYPE ty_issue RETURNING VALUE(r) TYPE string.
    " the row reports an error that is still there (not one a later round resolved)
    METHODS is_error IMPORTING is_issue TYPE ty_issue RETURNING VALUE(r) TYPE abap_bool.
    METHODS fail IMPORTING i_text TYPE csequence RETURNING VALUE(r) TYPE string.
    METHODS save.

    METHODS display.
    METHODS fill_rows.
    METHODS on_link_click FOR EVENT link_click OF cl_salv_events_table IMPORTING row column.
    METHODS on_double_click FOR EVENT double_click OF cl_salv_events_table IMPORTING row column.
    METHODS move_log_details.
ENDCLASS.


CLASS lcl_kit IMPLEMENTATION.

  METHOD set_texts.
    " labels say what happens when the field is set (F1 explains the details)
    " fields without a label are not on the screen (SUBMIT only, F1 text in SHOW_HELP)
    t_b00    = 'Project'.
    t_url    = 'Entry repository (GitHub)'.
    b_load   = '@42@Load'.
    t_all    = 'Root package (all below)'.
    t_b01    = 'Mode'.
    t_inst   = 'Install, update or repair'.
    t_uninst = 'Uninstall (deletes objects and data)'.
    t_b02    = 'Execution'.
    t_trkorr = 'Record changes in request'.
    t_test   = 'Test run only (nothing is changed)'.
    t_force  = 'Do everything needed, incl. CRITICAL steps (no questions)'.
    t_b03    = 'Fiori apps: deploy up to step (app deployer, all apps)'.
    t_lpdev  = 'Developer: catalog, launchpad app, SU24 values'.
    t_lpbas  = '... and Basis: role with the catalogs, business catalog'.
    t_lpusr  = '... and My user: assign the role to the user'.
    t_b04    = 'Private repositories only: GitHub login'.
    t_gitdst = 'SM59 destination (github.com)'.
  ENDMETHOD.


  METHOD apply_defaults.
    " empty settings take the values of the installation descriptor. Role and business catalog are
    " proposals: on the screen they are filled once, an emptied field means "no such step"
    DATA(ls_desc) = lcl_descriptor=>gs.
    IF p_all IS INITIAL.
      p_all = ls_desc-root_package.
    ENDIF.
    IF p_tplac IS INITIAL.
      p_tplac = ls_desc-templates-abap_cloud.
    ENDIF.
    IF p_tplnac IS INITIAL.
      p_tplnac = ls_desc-templates-standard_abap.
    ENDIF.
    IF p_fac IS INITIAL.
      p_fac = ls_desc-fiori_auth_content-abap_cloud.
    ENDIF.
    IF p_facnac IS INITIAL.
      p_facnac = ls_desc-fiori_auth_content-standard_abap.
    ENDIF.
    IF i_proposals = abap_true.
      IF p_role IS INITIAL.
        p_role = ls_desc-launchpad-role.
      ENDIF.
      IF p_rolds IS INITIAL.
        p_rolds = ls_desc-launchpad-role_description.
      ENDIF.
      IF p_bcat IS INITIAL.
        p_bcat = ls_desc-launchpad-business_catalog.
      ENDIF.
    ENDIF.
  ENDMETHOD.


  METHOD screen_output.
    " the installation descriptor of the entry repository gives the defaults - read once per URL, and
    " only when requested ("Load" or Enter): the screen starts without repositories
    IF gv_load = abap_true AND gv_desc_url <> p_url.
      gv_desc_url = p_url.
      IF lcl_descriptor=>load( i_url = p_url i_json = p_desc ) = abap_true.
        apply_defaults( abap_true ).
      ELSE.
        MESSAGE lcl_descriptor=>gv_error TYPE 'S' DISPLAY LIKE 'W'.
      ENDIF.
    ENDIF.
    " Fiori block: install deploys up to a step, uninstall removes up to a step - by default
    " everything (role and assignment too); set when the user switches the mode, not for SUBMIT
    IF p_uninst = abap_true.
      t_b03   = 'Fiori apps: remove up to step (app deployer, all apps)'.
      t_lpdev = 'Developer: catalog, launchpad app, SU24 values'.
      t_lpbas = '... and Basis: role and business catalog (if created by the kit)'.
      t_lpusr = '... and My user: role assignment - everything (default)'.
    ELSE.
      t_b03   = 'Fiori apps: deploy up to step (app deployer, all apps)'.
      t_lpdev = 'Developer: catalog, launchpad app, SU24 values'.
      t_lpbas = '... and Basis: role with the catalogs, business catalog'.
      t_lpusr = '... and My user: assign the role to the user'.
    ENDIF.
    IF gv_mode_click = abap_true.
      gv_mode_click = abap_false.
      p_lpdev = xsdbool( p_uninst = abap_false ).
      p_lpbas = abap_false.
      p_lpusr = p_uninst.
    ENDIF.
    " repositories of the descriptor as check boxes: defaults once per mode and URL (install: the
    " required ones; uninstall: the installed ones), the labels every time - in uninstall mode with
    " the state read from the repository's package tree
    DATA(lt_repos) = COND #( WHEN gv_load = abap_true THEN lcl_descriptor=>gs-repositories ).
    DATA(lv_repo_key) = |{ p_uninst }{ p_url }|.
    DO 8 TIMES.
      DATA(lv_index) = sy-index.
      FIELD-SYMBOLS: <lv_check> TYPE any, <lv_label> TYPE any.
      UNASSIGN: <lv_check>, <lv_label>.
      DATA(lv_check_name) = |P_R{ lv_index }|.
      DATA(lv_label_name) = |T_R{ lv_index }|.
      ASSIGN (lv_check_name) TO <lv_check>.
      ASSIGN (lv_label_name) TO <lv_label>.
      CHECK <lv_check> IS ASSIGNED AND <lv_label> IS ASSIGNED.
      IF lv_index > lines( lt_repos ).
        CLEAR: <lv_check>, <lv_label>.
        CONTINUE.
      ENDIF.
      DATA(ls_repo) = lt_repos[ lv_index ].
      DATA lv_exists  TYPE abap_bool.
      DATA lv_objects TYPE i.
      CLEAR: lv_exists, lv_objects.
      IF p_uninst = abap_true.
        screen_repo_state( EXPORTING i_package = CONV #( to_upper( condense( ls_repo-package ) ) )
                           IMPORTING e_exists  = lv_exists
                                     e_objects = lv_objects ).
        " a repository others depend on goes after them
        DATA(lv_needed) = abap_false.
        LOOP AT lt_repos INTO DATA(ls_other).
          LOOP AT ls_other-depends_on INTO DATA(lv_dep).
            IF to_upper( condense( lv_dep ) ) = to_upper( condense( ls_repo-name ) ).
              lv_needed = abap_true.
            ENDIF.
          ENDLOOP.
        ENDLOOP.
        <lv_label> = |{ ls_repo-name }: | &&
                     COND string( WHEN lv_objects > 0 THEN |installed, { lv_objects } object(s)|
                                  WHEN lv_exists = abap_true THEN `only empty packages`
                                  ELSE `not installed` ) &&
                     COND string( WHEN lv_needed = abap_true AND lv_exists = abap_true THEN ` (uninstalled last)` ) &&
                     | - { ls_repo-description }|.
      ELSE.
        <lv_label> = |{ ls_repo-name } ({ COND string( WHEN ls_repo-optional = abap_true THEN `optional` ELSE `required` ) }): | &&
                     |{ ls_repo-description }|.
      ENDIF.
      IF gv_repo_key <> lv_repo_key.
        <lv_check> = xsdbool( ( p_uninst = abap_true AND lv_exists = abap_true )
                           OR ( p_uninst = abap_false AND ls_repo-optional = abap_false ) ).
      ELSEIF p_inst = abap_true AND ls_repo-optional = abap_false.
        <lv_check> = abap_true.
      ENDIF.
    ENDDO.
    IF lt_repos IS NOT INITIAL.
      gv_repo_key = lv_repo_key.
    ENDIF.
    LOOP AT SCREEN INTO DATA(ls_screen).
      " repository lines: only as many as the descriptor has; required ones cannot be deselected
      " when installing
      IF ( ls_screen-name CP 'P_R+' OR ls_screen-name CP 'T_R+' ) AND ls_screen-name+3(1) CA '12345678'.
        DATA(lv_line) = CONV i( ls_screen-name+3(1) ).
        IF lv_line > lines( lt_repos ).
          ls_screen-active = 0.
        ELSEIF ls_screen-name(1) = 'P' AND p_inst = abap_true AND lt_repos[ lv_line ]-optional = abap_false.
          ls_screen-input = 0.
        ENDIF.
        MODIFY SCREEN FROM ls_screen.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD screen_check.
    " "Load": read the descriptor again and give the repository check boxes their defaults (PBO)
    " the settings that came from the previous descriptor go as well (another project, other packages)
    IF sscrfields-ucomm = 'LOAD'.
      CLEAR: gv_desc_url, gv_repo_key, p_all, p_tplac, p_tplnac, p_fac, p_facnac, p_role, p_rolds, p_bcat, s_pref[].
      gv_load = abap_true.
      RETURN.
    ELSEIF sscrfields-ucomm = 'MODE'.
      gv_mode_click = abap_true.    " PBO sets the Fiori step of the new mode
      RETURN.
    ELSEIF sscrfields-ucomm IS INITIAL.
      gv_load = abap_true.    " Enter
    ENDIF.
    " a run needs the repositories of the descriptor on the screen
    " (SUBMIT and jobs pass S_REPO instead)
    IF sscrfields-ucomm = 'ONLI' AND gv_load = abap_false
       AND sy-batch = abap_false AND sy-calld = abap_false.
      MESSAGE `Read the installation descriptor first: button Load (or Enter)` TYPE 'E'.
    ENDIF.
    " a real run in a root package with change recording needs a request: every change is recorded
    CHECK sscrfields-ucomm = 'ONLI' OR sscrfields-ucomm = 'SJOB'.
    IF p_test = abap_false AND p_trkorr IS INITIAL AND p_all IS NOT INITIAL.
      SELECT SINGLE korrflag FROM tdevc WHERE devclass = @p_all INTO @DATA(lv_record).
      IF lv_record = abap_true.
        MESSAGE |Package { p_all } records changes: enter a request (or start a test run)| TYPE 'E'.
      ENDIF.
    ENDIF.
    " a real uninstall in the dialog: one confirmation (jobs and SUBMIT pass their parameters)
    IF p_uninst = abap_true AND p_test = abap_false AND p_nodisp = abap_false
       AND sy-batch = abap_false AND sy-calld = abap_false.
      confirm_uninstall( ).
    ENDIF.
  ENDMETHOD.


  METHOD screen_repo_state.
    " state of a repository for the uninstall screen: package there, objects in its tree (without
    " packages and without objects already deleted in an open request) - as the uninstall counts
    CLEAR: e_exists, e_objects.
    SELECT SINGLE @abap_true FROM tdevc WHERE devclass = @i_package INTO @e_exists.
    CHECK e_exists = abap_true.
    DATA lr_tree TYPE RANGE OF devclass.
    DATA lt_tree TYPE STANDARD TABLE OF devclass WITH EMPTY KEY.
    lt_tree = VALUE #( ( i_package ) ).
    DATA(lv_index) = 1.
    WHILE lv_index <= lines( lt_tree ).
      DATA(lv_parent) = lt_tree[ lv_index ].
      SELECT devclass FROM tdevc WHERE parentcl = @lv_parent INTO TABLE @DATA(lt_sub).
      APPEND LINES OF lt_sub TO lt_tree.
      lv_index += 1.
    ENDWHILE.
    lr_tree = VALUE #( FOR lv_pkg IN lt_tree ( sign = 'I' option = 'EQ' low = lv_pkg ) ).
    SELECT COUNT(*) FROM tadir
      WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_tree AND delflag = @space
      INTO @e_objects.
  ENDMETHOD.


  METHOD confirm_uninstall.
    " what goes, in the user's words; the default answer is Cancel
    DATA lt_names TYPE string_table.
    DATA lv_answer TYPE c LENGTH 1.
    DATA(lt_repos) = lcl_descriptor=>gs-repositories.
    DO 8 TIMES.
      DATA(lv_index) = sy-index.
      DATA(lv_check_name) = |P_R{ lv_index }|.
      ASSIGN (lv_check_name) TO FIELD-SYMBOL(<lv_check>).
      IF <lv_check> IS ASSIGNED AND <lv_check> = abap_true AND lv_index <= lines( lt_repos ).
        APPEND condense( lt_repos[ lv_index ]-name ) TO lt_names.
      ENDIF.
      UNASSIGN <lv_check>.
    ENDDO.
    DATA(lv_question) = |Uninstall { COND string( WHEN lt_names IS INITIAL THEN `the selected repositories`
                                                  ELSE concat_lines_of( table = lt_names sep = `, ` ) ) }? | &&
                        |Deletes their objects with all data, scheduled jobs, application logs and Fiori content| &&
                        COND string( WHEN p_lpdev = abap_false THEN ` incl. role` ) &&
                        COND string( WHEN p_trkorr IS NOT INITIAL THEN |; recorded in request { p_trkorr }| ) &&
                        |. Not reversible.| &&
                        COND string( WHEN p_force = abap_false
                                     THEN ` Without "Do everything needed" each CRITICAL step waits for a click.` ).
    CALL FUNCTION 'POPUP_TO_CONFIRM'
      EXPORTING
        titlebar              = 'Uninstall'
        text_question         = lv_question
        text_button_1         = 'Uninstall'
        icon_button_1         = 'ICON_DELETE'
        text_button_2         = 'Cancel'
        icon_button_2         = 'ICON_CANCEL'
        default_button        = '2'
        display_cancel_button = abap_false
      IMPORTING
        answer                = lv_answer
      EXCEPTIONS
        OTHERS                = 1.
    IF sy-subrc <> 0 OR lv_answer <> '1'.
      MESSAGE `Uninstall cancelled - nothing was changed` TYPE 'E'.
    ENDIF.
  ENDMETHOD.


  METHOD show_help.
    " F1 on a field: what happens, whether it is critical, reversible, transported
    DATA lv_what       TYPE string.
    DATA lv_critical   TYPE string VALUE `No.`.
    DATA lv_reversible TYPE string VALUE `Nothing to undo: the setting itself changes nothing.`.
    DATA lv_transport  TYPE string VALUE `Not applicable.`.
    CASE i_field.
      WHEN 'P_INST'.
        lv_what = `Checks the installation against the installation descriptor and the GitHub repositories, then ` &&
                  `installs what is missing, updates what differs (pull) and repairs what partial pulls left ` &&
                  `behind. An installation is a repair of an empty system. The repositories are the check ` &&
                  `boxes above (after Load); a real run executes the SAFE steps. Package ZAIK of earlier kit ` &&
                  `versions (former BAdI contract) is deleted when nothing outside it uses it (UNINST_AIK, CRITICAL).`.
        lv_critical = `The mode itself no. CRITICAL steps (column RISK) run only with P_FORCE or a click on the row.`.
        lv_reversible = `Per step - column EXPLAIN of the result list.`.
        lv_transport = `Every change is recorded in the request (field "Record changes in request").`.
      WHEN 'P_UNINST'.
        lv_what = `Removes the selected repositories in reverse order: launchpad content first, then all ` &&
                  `objects including table data (abapGit purge), the empty packages and the abapGit ` &&
                  `registration. The launchpad and SU24 content of the installation descriptor is deleted first ` &&
                  `- in the dialog by default up to the last Fiori step (role and assignment too; choose a lower ` &&
                  `step if you may not change roles). The empty root package stays. In uninstall mode the screen ` &&
                  `shows per repository whether it is installed (objects in its package tree); the installed ones ` &&
                  `are selected. A real uninstall in the dialog asks for confirmation once.`.
        lv_critical = `Yes: every uninstall step is CRITICAL and runs only with P_FORCE or a click on the row.`.
        lv_reversible = `Only by a new installation (table data is lost).`.
        lv_transport = `The deletions are recorded in the request - a transport deletes them in the follow-on ` &&
                       `systems as well. The abapGit registration is local.`.
      WHEN 'P_URL'.
        lv_what = `Entry repository on GitHub. The kit reads installer/installation-descriptor.json on branch main via HTTPS ` &&
                  `(raw.githubusercontent.com, SSL setup as for abapGit; otherwise through abapGit). The descriptor ` &&
                  `names root package, package structure with language versions, repositories, ` &&
                  `launchpad catalogs, apps and job catalogs - the kit contains no project-specific values. ` &&
                  `Reading changes nothing. A single app without Git: report ZAIK_APP_DEPLOYER.`.
      WHEN 'P_ALL'.
        lv_what = `Root package of the installation (default from the installation descriptor). The packages of ` &&
                  `the descriptor are created below it, all checks look at this tree only. Create it beforehand ` &&
                  `as ABAP for Cloud Development, together with the two template packages (software component ` &&
                  `and transport layer differ per system).`.
      WHEN 'P_TRKORR'.
        lv_what = `Request in which the kit records every change (packages, pulls, activation, launchpad, SU24), ` &&
                  `so that a transport landscape receives the same state. Needed for a real run when the root ` &&
                  `package records changes; a local root package needs none.`.
        lv_transport = `Yes - this is the request that is transported.`.
      WHEN 'P_TEST'.
        lv_what = `Test run: the kit checks everything and shows for every step what it would do (status ` &&
                  `TESTED). Nothing is changed. Without the check mark the real run executes the SAFE steps; ` &&
                  `CRITICAL ones need P_FORCE or a click on the row.`.
      WHEN 'S_REPO'.
        lv_what = `Repositories (names from the installation descriptor) for runs without dialog (SUBMIT, ` &&
                  `background). Empty: install = the required repositories, uninstall = all. Required ` &&
                  `repositories and the repositories a selected one depends on are always included. In dialog ` &&
                  `the check boxes instead.`.
      WHEN 'P_SAFE'.
        lv_what = `Runs without dialog: executes all SAFE steps (official APIs, recorded in the request) in ` &&
                  `rounds until nothing is left - one run installs everything. Without it the kit only checks. ` &&
                  `In dialog the SAFE steps always run.`.
        lv_reversible = `Per step - column EXPLAIN.`.
        lv_transport = `Yes, in the request.`.
      WHEN 'S_GO'.
        lv_what = `Runs without dialog: CRITICAL categories (column RISK, e.g. UNINST_OBJ, LANG_DASH; patterns ` &&
                  `like UNINST_* allowed) that may run. Critical steps change tables directly where SAP has no ` &&
                  `API, delete data or uninstall; without a go they stay open with GO NEEDED. Read column ` &&
                  `EXPLAIN in a test run first. In dialog: P_FORCE (all) or a click on the row.`.
        lv_critical = `Yes - this field is the go.`.
        lv_reversible = `Per category - column EXPLAIN.`.
        lv_transport = `Per category - column EXPLAIN.`.
      WHEN 'P_NODISP'.
        lv_what = `No result list and no popups (for SUBMIT from tests): the findings go to memory ID ` &&
                  `ZAIK_INSTALL_AND_REPAIR and to the run log ZAIK_RUN / ZAIK_RUN_ITEM (if it exists).`.
      WHEN 'P_TPLAC' OR 'P_TPLNAC'.
        lv_what = `Optional: package whose software component and transport layer the packages of this ` &&
                  `language version get (PKG_ATTR, package API). Empty (usual): new packages take them from the ` &&
                  `root package; Standard ABAP packages get component HOME if the root's component allows ABAP ` &&
                  `Cloud only. An installation descriptor may propose it (key templates, optional).`.
        lv_reversible = `Package attributes: in SE21/ADT.`.
        lv_transport = `Package changes are recorded in the request (R3TR DEVC).`.
      WHEN 'P_FAC' OR 'P_FACNAC'.
        lv_what = `Package for Fiori and authorization content, which is not part of a repository (service ` &&
                  `groups, SU22 values, technical catalogs, launchpad apps): the kit moves such objects there ` &&
                  `(FIORI_AUTH) and creates the launchpad content there. Default from the installation ` &&
                  `descriptor (key fioriAuthContent; the earlier key manualContent is still read). ` &&
                  `The Standard ABAP package receives the catalogs and the launchpad apps.`.
        lv_reversible = `Moved objects: move them back.`.
        lv_transport = `Moves and new content are recorded in the request.`.
      WHEN 'S_ROOT'.
        lv_what = `Packages (with subpackages) whose objects are checked; empty = the root package.`.
      WHEN 'S_PREF'.
        lv_what = `Names of the project's objects, to find them outside the package tree (objects without ` &&
                  `package, sources without TADIR entry, locks in other requests). Empty (usual): the names of ` &&
                  `all objects in the registered repositories (abapGit file list), read again every round. ` &&
                  `Patterns (e.g. ZPRC*) only to override.`.
      WHEN 'P_LPDEV'.
        lv_what = `Fiori apps of the installation descriptor, step Developer of the app deployer only: technical ` &&
                  `catalog, launchpad app and SU24 values (P_FACNAC, P_TRKORR). Role, business catalog and user ` &&
                  `assignment are left to the role administration.`.
        lv_transport = `In the request P_TRKORR.`.
      WHEN 'P_LPBAS' OR 'P_LPUSR'.
        lv_what = `Fiori apps of the installation descriptor up to step Basis (P_LPBAS) or My user (P_LPUSR) of ` &&
                  `the app deployer, for all apps: after step Developer it creates or extends the role P_ROLE ` &&
                  `(proposal launchpad.role, description launchpad.roleDescription) with the technical catalog(s) ` &&
                  `and the SU24 authorizations, generates the profile, fills the business catalog P_BCAT ` &&
                  `(customizing of this client); P_LPUSR also assigns the role to P_USER. Uninstall: removes the ` &&
                  `assignment and the references of the apps in the business catalog, deletes the role if the ` &&
                  `deployer or the kit created it (else removes the catalogs from its menu).`.
        lv_critical = `Changes authorizations of users.`.
        lv_reversible = `In PFCG/SU01 and the Launchpad Content Manager.`.
        lv_transport = `Role: in the customizing request for the role, if given. Business catalog: NOT ` &&
                       `transported (repeat in every client).`.
      WHEN 'P_USER'.
        lv_what = `User whose authorizations for the apps are checked (APP_AUTH, read only) and who gets the role ` &&
                  `with the Basis steps.`.
      WHEN 'P_ROLE'.
        lv_what = `Role of the Basis steps (proposal of the installation descriptor), no package. Empty = no role ` &&
                  `and no assignment. An existing role is extended (authorizations merged) and assigned; it is only ` &&
                  `deleted if the deployer or the kit created it. SAP roles (SAP_*) are never changed. Description: ` &&
                  `P_ROLDS (proposal: launchpad.roleDescription).`.
      WHEN 'P_BCAT'.
        lv_what = `Business catalog of the Basis steps (proposal of the installation descriptor), customizing of ` &&
                  `this client: no package, no request. Empty = no business catalog step.`.
      WHEN 'P_RLTRK'.
        lv_what = `Customizing request in which the role of the Basis steps is recorded (roles have no package); ` &&
                  `empty = not recorded.`.
      WHEN 'P_TARGET'.
        lv_what = `Package for objects without valid package (NO_PACKAGE); empty = no repair offered.`.
        lv_reversible = `Assign the objects back.`.
        lv_transport = `Not recorded by the kit.`.
      WHEN 'P_LANGV'.
        lv_what = `ABAP language version for objects with version '-' (LANG_DASH): 5 = ABAP for Cloud ` &&
                  `Development, blank = Standard ABAP.`.
        lv_critical = `The repair is CRITICAL (direct table change) and runs only with a go.`.
      WHEN 'P_WL'.
        lv_what = `Tool: puts the CDS/RAP objects of the installation into the inactive worklist, so that one ` &&
                  `mass activation activates them (e.g. views with errors that are not inactive).`.
        lv_reversible = `Remove them from the worklist.`.
        lv_transport = `Local only; the activation is recorded in a request.`.
      WHEN 'P_GITDST'.
        lv_what = `Only for private repositories: name of an SM59 destination of type G (HTTP connection to ` &&
                  `external server) - host github.com, port 443, SSL active (certificate ANONYM), basic ` &&
                  `authentication with your GitHub user and a token with read access to the repositories of ` &&
                  `the descriptor (fine-grained, read-only, with an expiry date) as password. The kit tests ` &&
                  `the destination (GIT_DEST) and makes abapGit use it for the repositories of the ` &&
                  `descriptor only (other repositories stay without login): its user exit ` &&
                  `ZCL_ABAPGIT_USER_EXIT, created in $TMP if there is none (GIT_EXIT). The installation ` &&
                  `descriptor is then read through abapGit. Public repositories need no destination.`.
        lv_critical = `No. The token stays in the SAP secure store of the destination: nobody can read it back, ` &&
                      `it is neither on the screen nor in a variant. The exit affects abapGit for all users: ` &&
                      `requests for the listed repositories go through the destination.`.
        lv_reversible = `Yes: delete the class ZCL_ABAPGIT_USER_EXIT (SE24) and the destination (SM59).`.
        lv_transport = `Not transported: the exit is local ($TMP), destinations are maintained per system.`.
      WHEN 'P_FORCE'.
        lv_what = `Do everything needed in one run, without questions: the SAFE steps and every CRITICAL ` &&
                  `category of the chosen mode (a go for all, like S_GO = *). Uninstall: deletes the selected ` &&
                  `repositories with their data in one go. Start a test run first to see what will happen.`.
        lv_critical = `Yes - this is the explicit go for all CRITICAL steps (column RISK, EXPLAIN).`.
        lv_reversible = `Per step, see EXPLAIN; an uninstall only by a new installation.`.
        lv_transport = `Every change in P_TRKORR.`.
      WHEN 'P_REPOS'.
        lv_what = `Repositories of the installation descriptor (read when the entry repository is entered). ` &&
                  `Install: the required ones always, optional ones by choice, plus what they depend on. ` &&
                  `Uninstall: the checked ones (all by default). Without dialog: S_REPO.`.
        lv_reversible = `Install: uninstall; uninstall: new installation.`.
        lv_transport = `Every change in P_TRKORR.`.
      WHEN 'P_VERIFY'.
        lv_what = `After a real installation: ABAP Unit tests (risk level harmless) and ATC with the system ` &&
                  `default check variant for every installed repository (VERIFY_UNIT, VERIFY_ATC). Failed tests ` &&
                  `are errors, priority 1 findings warnings. Takes a few minutes per repository.`.
        lv_critical = `No - it only reads and checks; the ATC result is also kept in the ATC result list.`.
        lv_reversible = `Nothing to reverse.`.
        lv_transport = `Nothing is recorded.`.
      WHEN OTHERS.
        RETURN.
    ENDCASE.
    DATA(lv_html) =
      |<html><body style="font-family:Arial,sans-serif;font-size:10pt">| &&
      |<p><b>What happens:</b> { escape( val = lv_what format = cl_abap_format=>e_html_text ) }</p>| &&
      |<p><b>Critical:</b> { escape( val = lv_critical format = cl_abap_format=>e_html_text ) }</p>| &&
      |<p><b>Reversible:</b> { escape( val = lv_reversible format = cl_abap_format=>e_html_text ) }</p>| &&
      |<p><b>Transported:</b> { escape( val = lv_transport format = cl_abap_format=>e_html_text ) }</p>| &&
      |</body></html>|.
    cl_abap_browser=>show_html( title       = CONV #( i_field )
                                html_string = lv_html
                                size        = cl_abap_browser=>small ).
  ENDMETHOD.


  METHOD run.
    DATA lt_history TYPE tt_issue.
    DATA lv_last_signature TYPE string.
    DATA(lv_dialog) = xsdbool( sy-batch = abap_false AND p_nodisp = abap_false ).
    GET TIME STAMP FIELD mv_started.

    " one run at a time per system, test runs included (they read a state the other run changes)
    DATA(lv_holder) = lock_run( ).
    IF lv_holder IS NOT INITIAL.
      add( i_prio = 0 i_kind = c_install i_category = 'KIT_RUNNING' i_object = 'PROG' i_name = CONV #( c_kit )
           i_info = |Another run of { c_kit } is active ({ lv_holder }): two runs at once disturb each other - | &&
                    |nothing checked or changed; start again when it has ended (SM37 job, SM12 lock E_TABLE)| ).
      add_summary( ).
      save( ).
      IF p_nodisp = abap_false.
        display( ).
      ENDIF.
      RETURN.
    ENDIF.

    " only the kit's own package (P_KITONL): no project, no descriptor
    IF p_kitonl = abap_true.
      mv_safe = abap_true.
      find_kit( ).
      IF p_test = abap_false.
        mv_executed = abap_true.
      ENDIF.
      LOOP AT mt_issues ASSIGNING FIELD-SYMBOL(<ls_kit>) WHERE action IS NOT INITIAL.
        fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_kit> ).
      ENDLOOP.
      add_summary( ).
      save( ).
      IF p_nodisp = abap_false.
        display( ).
      ENDIF.
      RETURN.
    ENDIF.

    " a real run from the screen executes the SAFE steps (no step popup); P_FORCE is the go for
    " every CRITICAL category as well - "do everything needed"
    mv_safe = xsdbool( p_safe = abap_true OR p_force = abap_true OR lv_dialog = abap_true ).
    mr_go = CORRESPONDING #( s_go[] ).
    IF p_force = abap_true.
      APPEND VALUE #( sign = 'I' option = 'CP' low = '*' ) TO mr_go.
    ENDIF.

    " private repositories: the descriptor is read through abapGit, which needs the destination
    " and its exit first - both before anything else
    IF p_gitdst IS NOT INITIAL.
      find_git_login( VALUE #( ( CONV #( p_url ) ) ) ).
      LOOP AT mt_issues ASSIGNING FIELD-SYMBOL(<ls_git>) WHERE category = 'GIT_EXIT' AND action IS NOT INITIAL.
        IF p_test = abap_false.
          mv_executed = abap_true.
        ENDIF.
        fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_git> ).
      ENDLOOP.
      " a missing destination, a foreign exit or an exit not yet created (test run, no go): the
      " descriptor is not readable - show why instead of NO_DESCRIPTOR
      LOOP AT mt_issues TRANSPORTING NO FIELDS WHERE category CP 'GIT_*' AND status <> c_done.
        add_summary( ).
        save( ).
        IF p_nodisp = abap_false.
          display( ).
        ENDIF.
        RETURN.
      ENDLOOP.
    ENDIF.

    " installation descriptor: read again for every run (the screen may show an older state)
    IF lcl_descriptor=>load( i_url = p_url i_json = p_desc ) = abap_false.
      add( i_prio = 0 i_kind = c_install i_category = 'NO_DESCRIPTOR' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = lcl_descriptor=>gv_error ).
      add_summary( ).
      save( ).
      IF p_nodisp = abap_false.
        display( ).
      ENDIF.
      RETURN.
    ELSE.
      " role and business catalog are proposed here only when no screen proposed them
      apply_defaults( xsdbool( gv_desc_url IS INITIAL ) ).
    ENDIF.
    " private repositories: every repository of the descriptor through the destination (the entry
    " repository was enough to read the descriptor)
    IF p_gitdst IS NOT INITIAL.
      find_git_login( it_urls     = VALUE #( FOR ls_git_repo IN lcl_descriptor=>gs-repositories
                                             ( CONV #( ls_git_repo-url ) ) )
                      i_dest_test = abap_false ).
      LOOP AT mt_issues ASSIGNING <ls_git> WHERE category = 'GIT_EXIT' AND action IS NOT INITIAL
                                              AND status <> c_done.
        IF p_test = abap_false.
          mv_executed = abap_true.
        ENDIF.
        fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_git> ).
      ENDLOOP.
    ENDIF.
    IF lv_dialog = abap_true.
      IF start_dialog( ) = abap_false.
        RETURN.
      ENDIF.
    ELSE.
      select_repositories( abap_false ).
    ENDIF.

    " test run: one round, every step shows what it would do. Real run: detection and the chosen
    " steps repeat in rounds while there is progress; a new installation of four repositories needs
    " 8 rounds before the object checks run - the round limit is only a safety net
    DATA(lv_rounds) = COND i( WHEN p_test = abap_true THEN 1 ELSE 16 ).
    DATA(lv_derive_names) = xsdbool( s_pref[] IS INITIAL ).
    DATA(lv_round) = 0.

    resolve_packages( ).
    WHILE lv_round < lv_rounds.
      lv_round += 1.
      IF lv_round > 1.
        " keep what the previous round repaired or tried
        LOOP AT mt_issues INTO DATA(ls_done)
             WHERE result IS NOT INITIAL OR category = 'PULL_LOG' OR category = 'UNINST_LOG' OR category = 'LOG_DETAIL'
                OR category = 'UNINST_LP_REF'.
          APPEND ls_done TO lt_history.
        ENDLOOP.
        CLEAR mt_issues.
      ENDIF.
      " the project's object names (checks outside the package tree): from the repositories, every
      " round - a repository registered in the previous round counts from now on
      IF lv_derive_names = abap_true.
        derive_object_names( ).
      ENDIF.

      IF p_uninst = abap_true.
        detect_uninstall( ).
      ELSE.
        detect( ).
      ENDIF.
      IF count_status( i_status = c_open i_open_only = abap_true ) = 0.
        EXIT.
      ENDIF.
      IF p_test = abap_true.
        fix_all( ).
        EXIT.
      ENDIF.
      IF mv_safe = abap_false AND mr_go IS INITIAL.
        EXIT.    " nothing to execute: check only
      ENDIF.
      mv_executed = abap_true.
      fix_all( ).
      " no progress = nothing done AND the same open findings as in the previous round (a pull that
      " fails may create packages whose attributes the next detection repairs, e.g. Standard ABAP
      " subpackages created as ABAP Cloud like their parent)
      DATA(lv_signature) = ``.
      LOOP AT mt_issues INTO DATA(ls_open) WHERE action IS NOT INITIAL AND status <> c_done.
        lv_signature = |{ lv_signature }{ ls_open-category }:{ ls_open-obj_name };|.
      ENDLOOP.
      IF count_status( c_done ) = 0 AND lv_signature = lv_last_signature.
        EXIT.
      ENDIF.
      lv_last_signature = lv_signature.
    ENDWHILE.
    " after a pull or purge: the gateway hub still has the old service groups in its cache (apps
    " fail with "Failed to load UI5 component", gateway log: service alias cache outdated)
    IF mv_gw_cache = abap_true.
      add( i_kind = c_follow i_category = 'GW_CACHE' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = `Pull or uninstall ran: gateway cache and UI5 app index refreshed`
           i_action = 'Refresh caches (SAP reports)' ).
      ASSIGN mt_issues[ lines( mt_issues ) ] TO FIELD-SYMBOL(<ls_cache>).
      CLEAR mv_failed.
      <ls_cache>-result = refresh_caches( ).
      <ls_cache>-status = COND #( WHEN mv_failed = abap_true THEN c_failed ELSE c_done ).
    ENDIF.
    " earlier rounds: kept unless the last round has a row for the same finding (no doubles). An
    " error of an earlier round whose finding the last round no longer has was resolved by a later
    " round (e.g. a pull that needed a package with change recording first): it no longer counts
    LOOP AT lt_history ASSIGNING FIELD-SYMBOL(<ls_hist>) WHERE category <> 'PULL_LOG' AND category <> 'UNINST_LOG'
                                                         AND category <> 'LOG_DETAIL'.
      IF line_exists( mt_issues[ category = <ls_hist>-category obj_name = <ls_hist>-obj_name ] ).
        DELETE lt_history.
      ELSEIF is_error( <ls_hist> ) = abap_true.
        <ls_hist>-result = |{ c_resolved } { <ls_hist>-result }|.
        <ls_hist>-status = c_done.
      ENDIF.
    ENDLOOP.
    INSERT LINES OF lt_history INTO mt_issues INDEX 1.
    " a root package from an earlier screen or a caller that is not the descriptor's: the run built
    " or removed another tree than the descriptor describes
    IF p_all <> lcl_descriptor=>gs-root_package.
      add( i_prio = 1 i_kind = c_struct i_category = 'KIT_CHECK' i_object = 'DEVC' i_name = CONV #( p_all )
           i_warn = abap_true
           i_info = |Root package { p_all } differs from rootPackage { lcl_descriptor=>gs-root_package } of the | &&
                    |installation descriptor ({ lcl_descriptor=>gv_source }) - check P_ALL| ).
    ENDIF.

    " log rows of several rounds: each message once
    DATA lt_seen TYPE SORTED TABLE OF string WITH UNIQUE KEY table_line.
    LOOP AT mt_issues INTO DATA(ls_log) WHERE category = 'PULL_LOG' OR category = 'UNINST_LOG' OR category = 'LOG_DETAIL'.
      INSERT |{ ls_log-category }{ ls_log-obj_name }{ ls_log-info }| INTO TABLE lt_seen.
      IF sy-subrc <> 0.
        DELETE mt_issues.
      ENDIF.
    ENDLOOP.

    verify( ).
    add_plan( ).
    add_summary( ).
    save( ).
    IF p_nodisp = abap_false.
      display( ).
    ENDIF.
  ENDMETHOD.


  METHOD start_dialog.
    " abapGit developer version first: the kit calls its global classes (the standalone version keeps
    " them local to its program) - without it no registration, pull or purge
    IF abapgit_installed( ) = abap_false.
      MESSAGE |abapGit developer version missing (class ZCL_ABAPGIT_REPO_SRV) - the standalone version | &&
              |is not enough. In it: "New Online" https://github.com/abapGit/abapGit into a local package | &&
              |(e.g. $ABAPGIT), pull, then start the kit again.| TYPE 'I' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.
    " no popups: the repositories come from the check boxes of the screen, the Basis steps (role)
    " from P_LPBAS/P_LPUSR, the go for CRITICAL steps from P_FORCE / S_GO
    IF s_repo[] IS INITIAL.
      DO lines( lcl_descriptor=>gs-repositories ) TIMES.
        CHECK sy-index <= 8.
        DATA(lv_index) = sy-index.
        DATA(lv_check_name) = |P_R{ lv_index }|.
        ASSIGN (lv_check_name) TO FIELD-SYMBOL(<lv_check>).
        IF sy-subrc = 0 AND <lv_check> = abap_true.
          APPEND VALUE #( sign = 'I' option = 'EQ' low = lcl_descriptor=>gs-repositories[ lv_index ]-name ) TO s_repo.
        ENDIF.
      ENDDO.
      " uninstall: none checked means none (S_REPO empty would mean all)
      IF s_repo[] IS INITIAL AND p_uninst = abap_true.
        APPEND VALUE #( sign = 'I' option = 'EQ' low = '-' ) TO s_repo.
      ENDIF.
    ENDIF.
    r = select_repositories( abap_false ).
  ENDMETHOD.


  METHOD select_repositories.
    " install: required repositories always, optional ones by choice, plus what they depend on;
    " uninstall: every repository can be chosen. Without dialog S_REPO decides (empty: install =
    " required ones, uninstall = all)
    DATA lt_rows TYPE tt_choice.
    DATA(lr_names) = s_repo[].
    LOOP AT lr_names ASSIGNING FIELD-SYMBOL(<ls_name>).
      <ls_name>-low = to_upper( <ls_name>-low ).
    ENDLOOP.
    DELETE lr_names WHERE low IS INITIAL.
    DATA(lv_install) = xsdbool( p_uninst = abap_false ).
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo).
      DATA(lv_upper) = to_upper( ls_repo-name ).
      DATA(lv_required) = xsdbool( lv_install = abap_true AND ls_repo-optional = abap_false ).
      DATA(lv_named) = xsdbool( lr_names IS NOT INITIAL AND lv_upper IN lr_names ).
      APPEND VALUE #( sel  = xsdbool( lv_required = abap_true OR lv_named = abap_true
                                      OR ( lr_names IS INITIAL AND lv_install = abap_false ) )
                      name = ls_repo-name
                      kind = COND #( WHEN ls_repo-optional = abap_true THEN 'Optional' ELSE 'Required' )
                      info = ls_repo-description ) TO lt_rows.
    ENDLOOP.
    IF i_dialog = abap_true.
      IF popup_select( EXPORTING i_title = COND string( WHEN lv_install = abap_true
                                                        THEN `Install which repositories? (required ones always)`
                                                        ELSE `Uninstall which repositories? (objects and data)` )
                       CHANGING  ct_rows = lt_rows ) = abap_false.
        RETURN.
      ENDIF.
    ENDIF.
    CLEAR mt_repo_sel.
    LOOP AT lt_rows INTO DATA(ls_row) WHERE sel = abap_true OR kind = 'Required'.
      CHECK ls_row-sel = abap_true OR lv_install = abap_true.
      APPEND to_upper( condense( ls_row-name ) ) TO mt_repo_sel.
    ENDLOOP.
    IF lv_install = abap_true.
      DO lines( lcl_descriptor=>gs-repositories ) TIMES.
        LOOP AT lcl_descriptor=>gs-repositories INTO ls_repo.
          CHECK line_exists( mt_repo_sel[ table_line = to_upper( ls_repo-name ) ] ).
          LOOP AT ls_repo-depends_on INTO DATA(lv_depends).
            IF NOT line_exists( mt_repo_sel[ table_line = to_upper( lv_depends ) ] ).
              APPEND to_upper( lv_depends ) TO mt_repo_sel.
            ENDIF.
          ENDLOOP.
        ENDLOOP.
      ENDDO.
    ENDIF.
    r = abap_true.
  ENDMETHOD.


  METHOD popup_select.
    " SAP's selection popup with check boxes; r = false: cancelled
    DATA lv_exit  TYPE c LENGTH 1.
    DATA lv_title TYPE c LENGTH 80.
    lv_title = i_title.
    DATA(lt_fieldcat) = VALUE slis_t_fieldcat_alv(
      ( fieldname = 'SEL'  tabname = 'CT_ROWS' seltext_s = 'Run' seltext_m = 'Selected' seltext_l = 'Selected'
        checkbox = abap_true input = abap_true outputlen = 3 inttype = 'C' intlen = 1 )
      ( fieldname = 'NAME' tabname = 'CT_ROWS' seltext_s = 'Name' seltext_m = 'Name' seltext_l = 'Name'
        outputlen = 20 inttype = 'C' intlen = 30 )
      ( fieldname = 'KIND' tabname = 'CT_ROWS' seltext_s = 'Kind' seltext_m = 'Kind' seltext_l = 'Kind'
        outputlen = 10 inttype = 'C' intlen = 12 )
      ( fieldname = 'INFO' tabname = 'CT_ROWS' seltext_s = 'Info' seltext_m = 'Description' seltext_l = 'Description'
        outputlen = 120 inttype = 'C' intlen = 250 ) ).
    CALL FUNCTION 'REUSE_ALV_POPUP_TO_SELECT'
      EXPORTING
        i_title               = lv_title
        i_selection           = abap_true
        i_zebra               = abap_true
        i_checkbox_fieldname  = 'SEL'
        i_tabname             = 'CT_ROWS'
        it_fieldcat           = lt_fieldcat
        i_screen_start_column = 5
        i_screen_start_line   = 3
        i_screen_end_column   = 170
        i_screen_end_line     = 20
      IMPORTING
        e_exit                = lv_exit
      TABLES
        t_outtab              = ct_rows
      EXCEPTIONS
        OTHERS                = 1.
    r = xsdbool( sy-subrc = 0 AND lv_exit = abap_false ).
  ENDMETHOD.


  METHOD all_selected.
    r = abap_true.
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo).
      IF NOT line_exists( mt_repo_sel[ table_line = to_upper( ls_repo-name ) ] ).
        r = abap_false.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD may_execute.
    " explicit go (S_GO, P_FORCE, click on the row) for any category; otherwise SAFE steps only
    " (dialog, P_SAFE, P_FORCE)
    IF mr_go IS NOT INITIAL AND i_category IN mr_go.
      r = abap_true.
      RETURN.
    ENDIF.
    r = xsdbool( is_critical( i_category ) = abap_false AND mv_safe = abap_true ).
  ENDMETHOD.


  METHOD add_summary.
    " last row: what happened in this run - for a human at a glance and for an AI via SQL
    DATA(lv_done)  = 0.
    DATA(lv_open)  = 0.
    DATA(lv_go)    = 0.
    DATA(lv_error) = 0.
    DATA(lv_hint)  = 0.
    DATA(lv_ok)    = 0.
    DATA(lv_warn)  = 0.
    LOOP AT mt_issues INTO DATA(ls_issue) WHERE category <> 'PULL_LOG' AND category <> 'UNINST_LOG' AND category <> 'LOG_DETAIL'
                                            AND category NP 'PLAN_*'.
      IF ls_issue-result CS 'GO NEEDED'.
        lv_go += 1.
      ELSEIF is_error( ls_issue ) = abap_true.
        lv_error += 1.
      ELSEIF ls_issue-status = c_done.
        lv_done += 1.
      ELSEIF ls_issue-status = c_ok.
        lv_ok += 1.
      ELSEIF ls_issue-status = c_warn.
        lv_warn += 1.
      ELSEIF ls_issue-status = c_hint.
        lv_hint += 1.
      ELSE.
        lv_open += 1.
      ENDIF.
    ENDLOOP.
    " traffic light and verdict for the list header: all fine is visible at a glance
    DATA(lv_blocked) = xsdbool( line_exists( mt_issues[ prio = 0 ] ) ).
    DATA(lv_light) = COND #( WHEN lv_error > 0 OR lv_blocked = abap_true THEN c_red
                             WHEN lv_open > 0 OR lv_go > 0              THEN c_yellow
                             ELSE c_green ).
    mv_light    = COND #( WHEN lv_light = c_red THEN 'R' WHEN lv_light = c_yellow THEN 'Y' ELSE 'G' ).
    mv_errors   = lv_error.
    mv_warnings = lv_warn.
    mv_open     = lv_open + lv_go.
    mv_verdict = |{ COND string( WHEN p_test = abap_true THEN `Test run` ELSE `Run` ) }: | &&
                 COND string( WHEN lv_error > 0 THEN |{ lv_error } error(s) - see the red rows|
                              WHEN lv_blocked = abap_true THEN `blocked - see the red rows`
                              WHEN lv_open > 0 OR lv_go > 0
                                THEN |{ lv_open + lv_go } step(s) open - see the yellow rows|
                              WHEN p_test = abap_true AND lv_done = 0
                                THEN `all fine, nothing to do`
                              ELSE `all fine` ) &&
                 COND string( WHEN lv_warn > 0 THEN |, { lv_warn } warning(s) outside the kit| ).
    APPEND VALUE #( prio = 9 status = lv_light kind = 'Summary' category = 'SUMMARY' object = 'DEVC' obj_name = p_all
                    info = |{ COND string( WHEN p_test = abap_true THEN `Test run` ELSE `Run` ) }| &&
                           |{ COND string( WHEN p_uninst = abap_true THEN ` (uninstall)` ) }: | &&
                           |{ lv_done } done, { lv_open } open, { lv_go } need an explicit go, | &&
                           |{ lv_error } error(s), { lv_warn } warning(s), { lv_ok } OK, { lv_hint } hint(s); request | &&
                           |{ COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }; | &&
                           |repositories { concat_lines_of( table = mt_repo_sel sep = `, ` ) }| )
           TO mt_issues.
  ENDMETHOD.


  METHOD add_plan.
    " "found everything, this is what it is": repositories, catalogs, apps and job catalogs of the
    " installation with their state at the end of the run - green check = as the mode wants it
    " (install: there, uninstall: gone). Built at the end: a new installation has the service
    " bindings and job catalogs only after the pull; an uninstall read them before it deleted anything
    CHECK lcl_descriptor=>gs-repositories IS NOT INITIAL.
    read_descriptors( ).
    DATA(lv_want) = xsdbool( p_uninst = abap_false ).
    DATA lt_plan TYPE tt_issue.
    LOOP AT repo_catalog( ) INTO DATA(ls_repo).
      DATA(lv_installed) = xsdbool( package_exists( ls_repo-package ) = abap_true
                                    AND repo_registered( ls_repo-package ) = abap_true ).
      APPEND VALUE #( prio = -1 kind = 'Plan' category = 'PLAN_REPO' object = 'DEVC' obj_name = ls_repo-package
                      status = COND #( WHEN ls_repo-selected = abap_true AND lv_installed = lv_want THEN c_ok
                                       ELSE c_hint )
                      info = |{ ls_repo-name } ({ COND string( WHEN ls_repo-optional = abap_true THEN `optional`
                                                              ELSE `required` ) }| &&
                             |{ COND string( WHEN ls_repo-selected = abap_false THEN `, not selected` ) }): | &&
                             |{ ls_repo-url } - { COND string( WHEN lv_installed = abap_true THEN `installed`
                                                                ELSE `not installed` ) }| ) TO lt_plan.
    ENDLOOP.
    LOOP AT lcl_descriptor=>gs-launchpad-catalogs INTO DATA(ls_catalog).
      SELECT SINGLE @abap_true FROM sui_tm_mm_cat WHERE id = @ls_catalog-id INTO @DATA(lv_catalog).
      DATA(lv_cat_exists) = xsdbool( sy-subrc = 0 ).
      APPEND VALUE #( prio = -1 kind = 'Plan' category = 'PLAN_CATALOG' object = 'UIAC' obj_name = ls_catalog-id
                      status = COND #( WHEN lv_cat_exists = lv_want THEN c_ok ELSE c_hint )
                      info = |Catalog { ls_catalog-id } "{ VALUE #( ls_catalog-titles[ 1 ]-title OPTIONAL ) }": | &&
                             |{ COND string( WHEN lv_cat_exists = abap_true THEN `exists` ELSE `missing` ) }| ) TO lt_plan.
      CLEAR lv_catalog.
    ENDLOOP.
    LOOP AT mt_descriptors INTO DATA(ls_desc).
      DATA(ls_su24) = ls_desc-descriptor-su24.
      DATA(lv_objects) = concat_lines_of( table = VALUE string_table( FOR ls_auth IN ls_su24-authorizations
                                                                      ( ls_auth-object ) ) sep = `, ` ).
      SELECT SINGLE @abap_true FROM usobhash AS h
        INNER JOIN usobx_c AS x ON x~name = h~name AND x~type = h~type
        WHERE h~pgmid = 'R3TR' AND h~object = @ls_su24-object AND h~obj_name = @ls_su24-name
        INTO @DATA(lv_su24).
      DATA(lv_su24_exists) = xsdbool( sy-subrc = 0 ).
      DATA(lv_su24_text) = COND string( WHEN ls_su24-object IS INITIAL THEN `no SU24 values`
                                        ELSE |SU24 { lv_objects } { COND string( WHEN lv_su24_exists = abap_true
                                                                                 THEN `exist` ELSE `missing` ) }| ).
      DATA(lv_su24_ok) = xsdbool( ls_su24-object IS INITIAL OR lv_su24_exists = lv_want ).
      DATA(ls_app) = ls_desc-descriptor-launchpad_app.
      IF ls_app-semantic_object IS NOT INITIAL.
        SELECT SINGLE @abap_true FROM sui_tm_mm_app
          WHERE cat_id = @ls_app-catalog AND sem_obj = @ls_app-semantic_object AND sem_act = @ls_app-action
          INTO @DATA(lv_app).
        DATA(lv_app_exists) = xsdbool( sy-subrc = 0 ).
        DATA(ls_text) = VALUE #( ls_app-texts[ langu = CONV string( sy-langu ) ]
                                 DEFAULT VALUE #( ls_app-texts[ 1 ] OPTIONAL ) ).
        APPEND VALUE #( prio = -1 kind = 'Plan' category = 'PLAN_APP' object = ls_desc-object obj_name = ls_desc-obj_name
                        status = COND #( WHEN lv_app_exists = lv_want AND lv_su24_ok = abap_true THEN c_ok ELSE c_hint )
                        info = |App "{ ls_text-title }{ COND string( WHEN ls_text-subtitle IS NOT INITIAL
                                                                      THEN | - { ls_text-subtitle }| ) }" | &&
                               |({ ls_app-ui5_app_id }): BSP { ls_app-bsp }, { ls_app-semantic_object }-| &&
                               |{ ls_app-action } in { ls_app-catalog }; launchpad app | &&
                               |{ COND string( WHEN lv_app_exists = abap_true THEN `exists` ELSE `missing` ) }, | &&
                               lv_su24_text ) TO lt_plan.
        CLEAR lv_app.
      ELSE.
        " a job catalog, or a service binding without launchpad app (SU24 only)
        APPEND VALUE #( prio = -1 kind = 'Plan'
                        category = COND #( WHEN ls_desc-object = 'SAJC' THEN 'PLAN_JOB' ELSE 'PLAN_APP' )
                        object = ls_desc-object obj_name = ls_desc-obj_name
                        status = COND #( WHEN lv_su24_ok = abap_true THEN c_ok ELSE c_hint )
                        info = |{ COND string( WHEN ls_desc-object = 'SAJC' THEN `Job catalog`
                                               ELSE `Service binding (no launchpad app)` ) } | &&
                               |{ ls_desc-obj_name }: { lv_su24_text }| ) TO lt_plan.
      ENDIF.
      CLEAR lv_su24.
    ENDLOOP.
    IF mt_descriptors IS INITIAL.
      DATA(lv_listed) = lines( lcl_descriptor=>gs-apps ) + lines( lcl_descriptor=>gs-job_catalogs ).
      APPEND VALUE #( prio = -1 kind = 'Plan' category = 'PLAN_APP' object = 'DEVC' obj_name = p_all status = c_hint
                      info = COND #( WHEN lv_listed = 0
                                       THEN `Apps and job catalogs: none in the installation descriptor ` &&
                                            `(keys apps, jobCatalogs) - no launchpad or SU24 content`
                                     WHEN p_uninst = abap_true
                                       THEN |Apps and job catalogs: { lv_listed } in the installation descriptor, | &&
                                            |none of their service bindings or job catalogs found below { p_all }|
                                     ELSE |Apps and job catalogs: { lv_listed } in the installation descriptor - | &&
                                          |their service bindings and job catalogs come with the repositories | &&
                                          |(shown after the pull)| ) ) TO lt_plan.
    ENDIF.
    LOOP AT lt_plan ASSIGNING FIELD-SYMBOL(<ls_plan>).
      <ls_plan>-explain = explain( <ls_plan>-category ).
    ENDLOOP.
    INSERT LINES OF lt_plan INTO mt_issues INDEX 1.
  ENDMETHOD.


  METHOD detect.
    " Prio 0 - the kit itself: this report up to date (KIT_OUTDATED), its package (KIT_UPDATE)
    find_kit( ).
    IF p_kitonl = abap_true.
      RETURN.
    ENDIF.
    " Prio 0 - precondition: root package exists and is ABAP for Cloud Development (+ abapGit)
    check_root( ).

    " Prio 1 - packages: structure and attributes (language version) before any object
    IF has_blocking( ) = abap_false.
      find_missing_packages( ).
      find_package_attributes( ).
      find_fiori_auth( ).
      find_obsolete_packages( ).
      find_record_packages( ).
    ENDIF.

    " Prio 2 - installation: repositories in the order of the descriptor, then activation
    IF has_blocking( ) = abap_false.
      find_foreign_locks( ).
      find_deletion_flag( ).
      find_repositories( ).
      find_inactive( ).
    ENDIF.

    " Prio 3 - objects: only when packages and installation are in order
    IF has_blocking( ) = abap_false.
      find_orphan_tadir( ).
      find_drafts_without_tadir( ).
      find_no_package( ).
      find_language_dash( ).
      find_worklist( ).
      find_g4ba_without_hash( ).
      find_orphan_locks( ).
      find_srvb_without_g4ba( ).
      find_g4ba_not_published( ).
      find_su24_empty( ).
      find_content( ).
      find_app_auth( ).
      IF p_wl = abap_true. find_to_worklist( ). ENDIF.
      find_user_mail( ).
    ELSE.
      add( i_prio = 3 i_kind = c_struct i_category = 'POSTPONED' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = `Object checks postponed: repair prio 0-2 first (packages, installation), then run again` ).
    ENDIF.

    " clean-up of earlier kit versions: package ZAIK (former BAdI contract), outside the project tree
    find_aik_package( ).

    SORT mt_issues BY prio kind category object obj_name.
    DELETE ADJACENT DUPLICATES FROM mt_issues COMPARING prio kind category object obj_name.
  ENDMETHOD.



  METHOD fix_all.
    " the kit's package first: the launchpad and SU24 steps (install and uninstall) call its app deployer
    " (KIT_OUTDATED, the report itself, comes alone: then nothing else is detected)
    LOOP AT mt_issues ASSIGNING FIELD-SYMBOL(<ls_kit>)
         WHERE ( category = 'KIT_OUTDATED' OR category = 'KIT_UPDATE' ) AND action IS NOT INITIAL.
      fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_kit> ).
    ENDLOOP.

    " uninstallation: repositories in reverse catalog order, then the rest of the root tree
    IF p_uninst = abap_true.
      DATA(lt_reverse) = repo_catalog( ).
      SORT lt_reverse BY step DESCENDING.
      LOOP AT lt_reverse INTO DATA(ls_reverse).
        LOOP AT mt_issues ASSIGNING FIELD-SYMBOL(<ls_uninst>)
             WHERE obj_name = ls_reverse-package AND action IS NOT INITIAL.
          fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_uninst> ).
          IF p_test = abap_false.
            COMMIT WORK.
          ENDIF.
        ENDLOOP.
      ENDLOOP.
      LOOP AT mt_issues ASSIGNING <ls_uninst> WHERE action IS NOT INITIAL.
        fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_uninst> ).   " skips what is done
      ENDLOOP.
      IF p_test = abap_false.
        COMMIT WORK.
      ENDIF.
      RETURN.
    ENDIF.

    " deterministic order: precondition, packages, repositories in catalog order (tools, core,
    " demos, tests), activation - then everything else
    DATA(lt_order) = VALUE string_table( ( `PKG_MISSING` ) ( `PKG_PARENT` ) ( `PKG_REPARENT` ) ( `PKG_TEXT` ) ( `PKG_LANG` ) ( `PKG_ATTR` ) ( `PKG_RECORD` ) ( `FIORI_AUTH` ) ( `PKG_OBSOLETE` )
                                         ( `TADIR_DELFLAG` ) ( `TADIR_STALE` ) ( `REPO_MISSING` ) ( `REPO_RELEASE` ) ( `RELEASE_OBJ` )
                                         ( `REPO_PULL` ) ( `INACTIVE` ) ).
    LOOP AT lt_order INTO DATA(lv_category).
      IF lv_category CP 'REPO*'.
        LOOP AT repo_catalog( ) INTO DATA(ls_repo).
          LOOP AT mt_issues ASSIGNING FIELD-SYMBOL(<ls_issue>)
               WHERE category = lv_category AND obj_name = ls_repo-package.
            fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_issue> ).
          ENDLOOP.
        ENDLOOP.
      ELSE.
        LOOP AT mt_issues ASSIGNING <ls_issue> WHERE category = lv_category.
          fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_issue> ).
        ENDLOOP.
      ENDIF.
      IF p_test = abap_false.
        COMMIT WORK.
      ENDIF.
    ENDLOOP.

    LOOP AT mt_issues ASSIGNING <ls_issue> WHERE action IS NOT INITIAL.
      fix( EXPORTING i_test = p_test CHANGING cs_issue = <ls_issue> ).   " skips what is done
    ENDLOOP.
    IF p_test = abap_false.
      COMMIT WORK.
    ENDIF.
  ENDMETHOD.


  METHOD count_status.
    IF i_open_only = abap_true.
      LOOP AT mt_issues TRANSPORTING NO FIELDS WHERE action IS NOT INITIAL AND status = i_status.
        r += 1.
      ENDLOOP.
    ELSE.
      LOOP AT mt_issues TRANSPORTING NO FIELDS WHERE status = i_status.
        r += 1.
      ENDLOOP.
    ENDIF.
  ENDMETHOD.


  METHOD resolve_packages.
    DATA lt_packages TYPE STANDARD TABLE OF devclass WITH EMPTY KEY.

    " object set: S_ROOT, empty = the root package
    IF s_root[] IS INITIAL.
      SELECT devclass FROM tdevc WHERE devclass = @p_all INTO TABLE @lt_packages.
    ELSE.
      SELECT devclass FROM tdevc WHERE devclass IN @s_root INTO TABLE @lt_packages.
    ENDIF.
    DATA(lv_index) = 1.
    WHILE lv_index <= lines( lt_packages ).
      DATA(lv_parent) = lt_packages[ lv_index ].
      SELECT devclass FROM tdevc WHERE parentcl = @lv_parent INTO TABLE @DATA(lt_sub).
      APPEND LINES OF lt_sub TO lt_packages.
      lv_index += 1.
    ENDWHILE.
    mr_packages = VALUE #( FOR p IN lt_packages ( sign = 'I' option = 'EQ' low = p ) ).
  ENDMETHOD.


  METHOD in_set.
    IF s_pref[] IS NOT INITIAL AND i_name IN s_pref.
      r = abap_true.
    ELSEIF mr_packages IS NOT INITIAL AND i_devclass IS NOT INITIAL AND i_devclass IN mr_packages.
      r = abap_true.
    ENDIF.
  ENDMETHOD.


  METHOD select_tadir.
    " Object set = packages OR object names of the repositories (S_PREF)
    IF mr_packages IS NOT INITIAL.
      SELECT object, obj_name, devclass FROM tadir
        WHERE pgmid = 'R3TR' AND object = @i_object AND devclass IN @mr_packages AND delflag = @space
        INTO TABLE @DATA(lt_by_package).
      INSERT LINES OF lt_by_package INTO TABLE rt.
    ENDIF.
    IF s_pref[] IS NOT INITIAL.
      SELECT object, obj_name, devclass FROM tadir
        WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name IN @s_pref AND delflag = @space
        INTO TABLE @DATA(lt_by_name).
      LOOP AT lt_by_name INTO DATA(ls_row).
        INSERT ls_row INTO TABLE rt.
      ENDLOOP.
    ENDIF.
  ENDMETHOD.


  METHOD primary_tables.
    rt = VALUE #(
      ( object = 'DEVC' table = 'TDEVC'            field = 'DEVCLASS' )
      ( object = 'DDLS' table = 'DDDDLSRC'         field = 'DDLNAME' )
      ( object = 'DCLS' table = 'ACMDCLSRC'        field = 'DCLNAME' )
      ( object = 'DDLX' table = 'DDLXSRC'          field = 'DDLXNAME' )
      ( object = 'SRVD' table = 'SRVDSRC'          field = 'SRVDNAME' )
      ( object = 'SRVB' table = 'SRVB_HEAD'        field = 'SRVB_NAME' )
      ( object = 'G4BA' table = '/IWBEP/I_V4_MSGR' field = 'GROUP_ID' )
      ( object = 'SMIM' table = 'SMIMLOIO'         field = 'LOIO_ID' )
      ( object = 'WAPA' table = 'O2APPL'           field = 'APPLNAME' )
      ( object = 'SICF' table = 'ICFSERVICE'       field = 'ICF_NAME' )
      ( object = 'CLAS' table = 'SEOCLASS'         field = 'CLSNAME' )
      ( object = 'INTF' table = 'SEOCLASS'         field = 'CLSNAME' )
      ( object = 'PROG' table = 'TRDIR'            field = 'NAME' )
      ( object = 'TABL' table = 'DD02L'            field = 'TABNAME' )
      ( object = 'DTEL' table = 'DD04L'            field = 'ROLLNAME' )
      ( object = 'DOMA' table = 'DD01L'            field = 'DOMNAME' )
      ( object = 'SUSH' table = 'USOBHASH'         field = 'NAME' )
      ( object = 'SUSO' table = 'TOBJ'             field = 'OBJCT' )
      ( object = 'BDEF' table = 'PROGDIR'          field = 'NAME' )
      ( object = 'ENHS' table = 'ENHSPOTHEADER'    field = 'ENHSPOT' )
      ( object = 'AUTH' table = 'AUTHX'            field = 'FIELDNAME' )
      ( object = 'SAJC' table = 'APJ_W_JCE_ROOT'   field = 'JOB_CATALOG_ENTRY_NAME' )
      ( object = 'SAJT' table = 'APJ_W_JT_ROOT'    field = 'JOB_TEMPLATE_NAME' )
      " transport object of a maintenance view and authorization class: abapGit deletes the
      " object but can leave the directory entry (uninstall stops with objects left)
      ( object = 'TOBJ' table = 'OBJH'             field = 'OBJECTNAME' )
      ( object = 'SUSC' table = 'TOBC'             field = 'OCLSS' )
      " OTR texts: TADIR name = package. A pull into a Standard ABAP package can leave an
      " entry without texts that abapGit never deletes (uninstall stops with objects left)
      ( object = 'SOTR' table = 'SOTR_HEAD'        field = 'PAKET' )
      ( object = 'SOTU' table = 'SOTR_HEADU'       field = 'PAKET' ) ).
  ENDMETHOD.


  METHOD object_exists.
    DATA lv_count TYPE i.
    DATA(lv_name) = CONV string( i_name ).
    DATA(lv_where) = ``.

    CASE i_object.
      WHEN 'SICF'.
        " TADIR: ICF name (15) + GUID of the parent node (25)
        lv_where = |ICF_NAME = '{ i_name(15) }' AND ICFPARGUID = '{ i_name+15(25) }'|.
      WHEN 'SUSH'.
        " TADIR: hash (30) + type (2)
        lv_where = |NAME = '{ i_name(30) }' AND TYPE = '{ i_name+30(2) }'|.
      WHEN 'BDEF'.
        " source in an include: name padded with '=' to 30 characters + 'BD'
        DATA(lv_include) = condense( lv_name ).
        WHILE strlen( lv_include ) < 30.
          lv_include = lv_include && `=`.
        ENDWHILE.
        lv_where = |{ i_field } = '{ lv_include }BD'|.
      WHEN OTHERS.
        REPLACE ALL OCCURRENCES OF `'` IN lv_name WITH `''`.
        lv_where = |{ i_field } = '{ lv_name }'|.
    ENDCASE.

    TRY.
        SELECT COUNT(*) FROM (i_table) WHERE (lv_where) INTO @lv_count.
        r = boolc( lv_count > 0 ).
      CATCH cx_sy_dynamic_osql_error.
        " table does not exist on this release: no finding
        r = abap_true.
    ENDTRY.
  ENDMETHOD.


  METHOD tadir_exists.
    SELECT SINGLE @abap_true FROM tadir
      WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @i_name
      INTO @r.
  ENDMETHOD.


  METHOD table_names.
    " names in a source table that are object names of the project (S_PREF)
    CHECK s_pref[] IS NOT INITIAL.
    DATA(lv_fields) = |DISTINCT { i_field }|.
    DATA(lv_where)  = |{ i_field } IN @s_pref{ i_extra }|.
    TRY.
        SELECT (lv_fields) FROM (i_table) WHERE (lv_where) INTO TABLE @rt.
      CATCH cx_sy_dynamic_osql_error.
        CLEAR rt.
    ENDTRY.
  ENDMETHOD.


  METHOD add.
    APPEND VALUE #( prio     = i_prio
                    status   = COND #( WHEN i_action IS NOT INITIAL THEN c_open
                                       WHEN i_warn = abap_true     THEN c_warn
                                       WHEN i_ok = abap_true       THEN c_ok
                                       ELSE c_hint )
                    kind     = i_kind
                    category = i_category
                    object   = i_object
                    obj_name = i_name
                    devclass = i_devclass
                    info     = i_info
                    action   = i_action
                    risk     = COND #( WHEN i_action IS INITIAL THEN space
                                       WHEN is_critical( i_category ) = abap_true THEN 'CRITICAL'
                                       ELSE 'SAFE' )
                    explain  = explain( i_category ) ) TO mt_issues.
  ENDMETHOD.


  METHOD is_critical.
    " critical = no official API for the change, data is deleted, or uninstall
    r = xsdbool( i_category = 'LANG_DASH' OR i_category = 'DRAFT_NOTADIR' OR i_category = 'G4BA_NOHASH'
              OR i_category = 'RELEASE_OBJ' OR i_category = 'TADIR_DELFLAG' OR i_category CP 'UNINST_*'
              OR i_category = 'PKG_OBSOLETE' OR i_category = 'PKG_REPARENT' ).
  ENDMETHOD.


  METHOD explain.
    " one text per category for human and AI alike: what the repair does, how it reaches a
    " transport landscape, its long-term effect and whether it can be undone
    r = SWITCH #( i_category
      WHEN 'PLAN_REPO'      THEN `Plan (read only): a repository of the installation descriptor - URL, package, whether ` &&
                                 `it is selected and installed. Changes nothing.`
      WHEN 'PLAN_CATALOG'   THEN `Plan (read only): a technical launchpad catalog of the installation descriptor and ` &&
                                 `whether it exists. Changes nothing.`
      WHEN 'PLAN_APP'       THEN `Plan (read only): an app of the installation descriptor (key apps, per service ` &&
                                 `binding) - UI5 app, BSP, semantic object and action, catalog, SU24 objects - and whether launchpad app and ` &&
                                 `SU24 values exist. Changes nothing; the steps are LP_APP and SU24_MISSING (install) or ` &&
                                 `UNINST_LP (uninstall).`
      WHEN 'PLAN_JOB'       THEN `Plan (read only): a job catalog of the installation descriptor (key jobCatalogs) - ` &&
                                 `SU24 objects and whether the SU24 values exist. Changes nothing.`
      WHEN 'KIT_RUNNING'    THEN `Hint only: another run of the kit holds the lock E_TABLE on ZAIK_INSTALL_AND_REPAIR ` &&
                                 `(SM12) - a job (SM37) or a dialog run. Two runs at once disturb each other, so this run ` &&
                                 `stopped before any check. Start it again when the other run has ended; a lock left by an ` &&
                                 `ended session disappears with it.`
      WHEN 'NO_DESCRIPTOR'  THEN `Hint only: the installation descriptor (installer/installation-descriptor.json of the entry ` &&
                                 `repository, branch main) could not be read or is invalid - nothing was checked. ` &&
                                 `Check the repository URL, the SSL setup (STRUST, as for abapGit) or pass P_DESC.`
      WHEN 'GIT_DEST'       THEN `Hint only: private repositories go through the SM59 destination P_GITDST - type G, host ` &&
                                 `github.com, port 443, SSL active (certificate ANONYM), basic authentication with the ` &&
                                 `GitHub user and a token with read access (fine-grained, read-only, expiry date) as ` &&
                                 `password. The kit tests it with a read of the entry repository; fix the destination ` &&
                                 `in SM59 (or renew the token), then run again. Nothing is changed.`
      WHEN 'GIT_EXIT'       THEN `Creates the abapGit user exit ZCL_ABAPGIT_USER_EXIT in $TMP (abapGit's own class API): ` &&
                                 `abapGit then sends the requests for the repositories of the descriptor through the ` &&
                                 `destination P_GITDST, for all users (pull, and abapGit's own screens without login ` &&
                                 `popup); every other repository stays without login (an expired token cannot stop ` &&
                                 `public ones). Only when there is no exit yet, or the kit's exit lacks a repository ` &&
                                 `(it is extended) or uses another destination - a foreign exit is never changed (hint). ` &&
                                 `Not transported; reversible: delete the class in SE24.`
      WHEN 'ROOT_LANG'      THEN `Hint only: the root package must be ABAP for Cloud Development, otherwise new ` &&
                                 `subpackages inherit Standard ABAP. The root package belongs to the customer, the kit ` &&
                                 `does not change it: set its language version in SE21/ADT (package properties), ` &&
                                 `or create it again as ABAP for Cloud Development while it is empty.`
      WHEN 'PKG_MISSING'    THEN `Creates the package via the package API with the language version of the installation ` &&
                                 `descriptor and component and transport layer of the template; recorded in ` &&
                                 `P_TRKORR. Long-term: the repositories are pulled into it. Reversible: delete the empty package.`
      WHEN 'NO_REQUEST' THEN `Stops the real run before anything changes: packages of the root tree record changes, ` &&
                                 `so every step needs a request. Without one the package API and abapGit fail late with ` &&
                                 `misleading messages ("already exists in the buffer") and abapGit creates missing ` &&
                                 `packages itself (without parent, component HOME). Enter a workbench request in P_TRKORR.`
      WHEN 'FAC_MISSING'    THEN `Stops the run: Fiori and authorization content (service group G4BA, SU22 values SUSH, ` &&
                                 `catalog, app) lies in a repository package, and the installation descriptor names no ` &&
                                 `package for it ("fioriAuthContent": {"abapCloud": ..., "standardAbap": ...}). abapGit ` &&
                                 `would delete the content on the next pull; the deletion fails and the whole pull stops. ` &&
                                 `Add fioriAuthContent to the descriptor (packages outside the repositories) - the kit ` &&
                                 `then moves the content there (FIORI_AUTH). As warning (no stop): the repositories ` &&
                                 `contain service bindings, whose publishing creates such content.`
      WHEN 'PKG_PARENT'     THEN `Moves a package of the descriptor structure that has no parent (e.g. a repository ` &&
                                 `package abapGit created itself) below its parent via the package API, with component and ` &&
                                 `transport layer by rule (template, else the parent) and change recording as the root; ` &&
                                 `recorded in P_TRKORR. Long-term: ABAP Cloud objects of the project may use each other ` &&
                                 `(same component). Reversible in SE21/ADT. The language version: PKG_LANG.`
      WHEN 'PKG_REPARENT'   THEN `CRITICAL: like PKG_PARENT, but the package hangs below another parent today - it may ` &&
                                 `belong to something else. Moves it below the parent of the installation descriptor ` &&
                                 `(package API, recorded in P_TRKORR). Reversible in SE21/ADT.`
      WHEN 'PKG_ATTR'       THEN `Sets software component, transport layer and change recording via the package API ` &&
                                 `(IF_PACKAGE->SET_ALL_ATTRIBUTES); recorded in P_TRKORR, so the follow-on systems get ` &&
                                 `the same attributes. Long-term: decides where changes are transported. Reversible in ` &&
                                 `SE21/ADT; SAP refuses changes that do not fit the content.`
      WHEN 'PKG_TEXT'       THEN `Sets the short text of the package to the one in package.devc.xml of its repository ` &&
                                 `(package API, recorded in P_TRKORR). Reason: abapGit deserializes a package on pull when ` &&
                                 `that file differs from the system (e.g. only the short text) and resets it to Standard ` &&
                                 `ABAP, component HOME, no parent. Reversible in SE21/ADT; the next pull sets the text anyway.`
      WHEN 'PKG_LANG'       THEN `Sets the ABAP language version of the package as the installation descriptor gives it ` &&
                                 `(package API IF_PACKAGE->SET_ALL_ATTRIBUTES with the sign PACKKIND, as abapGit does); ` &&
                                 `recorded in P_TRKORR. Typical cause: a pull reset the package (abapGit deserializes ` &&
                                 `package.devc.xml when its short text differs from the system). Reversible in SE21/ADT; ` &&
                                 `SAP refuses a version that does not fit the content.`
      WHEN 'FIORI_AUTH'     THEN `Moves the object to the package for Fiori and authorization content (TR_TADIR_INTERFACE) and records it ` &&
                                 `in P_TRKORR. Long-term: abapGit no longer tries to delete it on every pull. Reversible: move back.`
      WHEN 'PKG_OBSOLETE'   THEN `CRITICAL: deletes an empty package of the root tree (with its empty subpackages, abapGit ` &&
                                 `API, recorded in P_TRKORR) that nothing asks for any more: not in the installation ` &&
                                 `descriptor, no repository, no package for Fiori and authorization content - e.g. the ` &&
                                 `packages of an earlier name after FIORI_AUTH moved their content. A transport deletes ` &&
                                 `them in the follow-on systems as well. Reversible: create the package again.`
      WHEN 'PKG_RECORD'     THEN `Creates a subpackage of a repository that abapGit could not create ("Change recording ` &&
                                 `must be activated") via the package API with change recording, parent from the ` &&
                                 `repository folders, recorded in P_TRKORR; the next pull fills it. Reversible: delete it.`
      WHEN 'TADIR_STALE'    THEN `Deletes a TADIR entry with deletion flag whose object is gone and that is in no open ` &&
                                 `request (the request was released or deleted) via TR_TADIR_INTERFACE. Otherwise CTS ` &&
                                 `still treats the name as recorded: a new package demands change recording, a new ` &&
                                 `object finds no task. Not recorded (nothing to transport). Reversible: not needed.`
      WHEN 'UNINST_LOCKED'  THEN `Uninstall stopped for this repository before anything was deleted: objects of it are ` &&
                                 `locked in another open request than P_TRKORR, and CTS would refuse to record their ` &&
                                 `deletion in P_TRKORR. Release that request in SE09 (or enter it as P_TRKORR) and start ` &&
                                 `the uninstall again. The repositories it uses wait for it. Changes nothing.`
      WHEN 'LOG_DETAIL'     THEN `Single abapGit message behind a summary row (PULL_LOG, UNINST_LOG). Saved with the ` &&
                                 `run (ZAIK_RUN_ITEM), not shown in the result list: double-click the summary row. ` &&
                                 `Changes nothing.`
      WHEN 'LOCK_FOREIGN'   THEN `Hint only: objects of the installation are locked in another open request than ` &&
                                 `P_TRKORR. CTS records their deletion (uninstall) or new version (pull) only there and ` &&
                                 `refuses P_TRKORR ("No task for editing objects", "Change recording must be activated"). ` &&
                                 `Release the request or merge it into P_TRKORR (SE09) - the owner decides.`
      WHEN 'TADIR_DELFLAG'  THEN `CRITICAL: clears the deletion flag of an existing object directly in TADIR (the API ` &&
                                 `ignores the flag for entries locked in an open request) and records the object in ` &&
                                 `P_TRKORR, so a transport carries the object instead of its deletion. Long-term: abapGit ` &&
                                 `no longer treats it as missing. Reversible: delete the object.`
      WHEN 'REPO_MISSING'   THEN `Registers the GitHub repository in abapGit (local setting, not transported) and ` &&
                                 `excludes packages for newer releases. Long-term: the package is synchronized with GitHub. ` &&
                                 `Reversible: remove the repository in abapGit (objects stay).`
      WHEN 'REPO_RELEASE'   THEN `Excludes folders for a newer release in the local abapGit settings (not transported, ` &&
                                 `the repository is unchanged). Reversible in the abapGit repository settings.`
      WHEN 'RELEASE_OBJ'    THEN `CRITICAL: deletes objects that need a newer release via the abapGit API (they cannot ` &&
                                 `work here); the deletion is recorded in P_TRKORR. Directory entries left behind in the ` &&
                                 `open request get the deletion flag directly (no API). A new installation does not need ` &&
                                 `this: the folders are excluded before the first pull. Reversible on a newer release by a pull.`
      WHEN 'REPO_PULL'      THEN `Pulls the repository via the abapGit API: overwrite yes, data loss no; all changes are ` &&
                                 `recorded in P_TRKORR (transport). Long-term: the system has the GitHub state. Reversible ` &&
                                 `only by pulling an older state.`
      WHEN 'INACTIVE'       THEN `Records inactive objects in P_TRKORR (RS_CORR_INSERT) and activates them in passes. ` &&
                                 `Long-term: the objects run. Reversible: version management.`
      WHEN 'ORPHAN_TADIR'   THEN `Removes the object directory entry of an object that no longer exists ` &&
                                 `(TR_TADIR_INTERFACE). No object, so nothing to transport; blocks new imports otherwise. Not needed to undo.`
      WHEN 'NO_PACKAGE'     THEN `Assigns the object to P_TARGET via TR_TADIR_INTERFACE. Long-term: the object belongs ` &&
                                 `to that package and its transport route. Reversible: assign back.`
      WHEN 'WORKLIST'       THEN `Removes a worklist entry without object or without inactive version via the worklist API. ` &&
                                 `The active version stays as it is. Local only, nothing to transport.`
      WHEN 'SRVB_NO_G4BA'   THEN `Puts the binding into the inactive worklist (API) so that a mass activation takes it. ` &&
                                 `Local only; the activation itself is recorded in a request.`
      WHEN 'TO_WORKLIST'    THEN `Puts the object into the inactive worklist (API) so that a mass activation takes it. ` &&
                                 `Local only; the activation itself is recorded in a request.`
      WHEN 'USER_NO_MAIL'   THEN `Warning (ABAP-PRC specific): maintain the mail address in SU01 (the kit changes ` &&
                                 `no user data).`
      WHEN 'SU24_EMPTY'     THEN `Hint only: maintain SU24 default values (SU22/SU24 are not part of the repositories).`
      WHEN 'APP_AUTH'       THEN `Read only: lists what the application needs (S_START R3TR G4BA/SAJC <name> - the ` &&
                                 `start check of OData V4 services on S/4 -, SU24 proposals per activity) and checks P_USER with the standard check ` &&
                                 `AUTHORITY_CHECK (another user than yourself needs S_RFC for SU_RAUTH_CHECK_FOR_USER). ` &&
                                 `Roles are maintained by the role administration (PFCG), not by the kit.`
      WHEN 'AUTH_REQUEST'   THEN `Hint only: send this text to the role administration (Basis). With SU24 proposals ` &&
                                 `PFCG proposes the values when the service or job catalog is added to the role menu.`
      WHEN 'DEPLOYER'       THEN `Hint only: the app deployer ZAIK_APP_DEPLOYER is missing. It comes with the kit's local ` &&
                                 `package P_KITPKG (step KIT_UPDATE); the launchpad and SU24 steps run in it.`
      WHEN 'KIT_OUTDATED'   THEN `Stop: this report differs from installer/zaik_install_and_repair.abap on GitHub (branch ` &&
                                 `main, or P_KITSRC). The step (safe) checks the syntax of that version and writes it over ` &&
                                 `this report (INSERT REPORT; it stays where it is, e.g. $TMP, no request); nothing else ` &&
                                 `runs - start the report again. A version with syntax errors is not written. Undo: the ` &&
                                 `previous version from GitHub. Switch off: P_KITCHK = space.`
      WHEN 'KIT_CHECK'      THEN `Warning: the version of the kit on GitHub could not be read - this report was not ` &&
                                 `compared and runs as it is.`
      WHEN 'KIT_UPDATE'     THEN `Creates the local package P_KITPKG ($ZAIK, below $TMP) if missing, registers the kit's ` &&
                                 `repository (P_KITURL, branch main) in abapGit for it and pulls it: app deployer ` &&
                                 `ZAIK_APP_DEPLOYER, run log tables ZAIK_RUN and ` &&
                                 `ZAIK_RUN_ITEM. Every run does it first (P_KITUPD). Local objects: not transported, nothing ` &&
                                 `of the installed projects depends on them; an uninstall of a project does not touch them. ` &&
                                 `Reversible: abapGit uninstall of the package (deletes the run log).`
      WHEN 'KIT_WAITING'    THEN `Hint only: the former package ZAIK is registered in abapGit with the kit's repository - ` &&
                                 `a pull there would put the tools into ZAIK. KIT_UPDATE follows after UNINST_AIK.`
      WHEN 'LP_CATALOG'     THEN `Via the app deployer (ZAIK_APP_DEPLOYER): ` &&
                                 `creates the technical catalog (UIAC) with SAP's launchpad API CL_SUI_TM_CAT_WRITER ` &&
                                 `in the Standard ABAP package for Fiori and authorization content (P_FACNAC), recorded in P_TRKORR - a ` &&
                                 `transport brings it to the follow-on systems. Never overwrites. Business catalogs, spaces ` &&
                                 `and roles stay with the role administration (client-dependent). Reversible: delete the UIAC.`
      WHEN 'LP_APP'         THEN `Via the app deployer (ZAIK_APP_DEPLOYER): creates the launchpad app descriptor item (UIAD: target mapping and tile) with SAP's ` &&
                                 `launchpad API CL_SUI_TM_APP_WRITER in P_FACNAC, recorded in P_TRKORR. Only when the BSP ` &&
                                 `exists; never overwrites (found by catalog, semantic object and action). App and tile ` &&
                                 `ID are derived from catalog, semantic object and action (MD5), so a new installation ` &&
                                 `gets the same IDs and business catalogs keep working. Clear the ` &&
                                 `launchpad caches afterwards (/UI2/INVALIDATE_GLOBAL_CACHES). Reversible: delete the UIAD.`
      WHEN 'SU24_MISSING'   THEN `Via the app deployer (ZAIK_APP_DEPLOYER): writes the SU24 default values of the application (from the installation descriptor) with ` &&
                                 `SAP's SU24 API CL_SU2X_API incl. its consistency check, recorded in P_TRKORR. Only when ` &&
                                 `no SU24 values exist yet. Long-term: PFCG proposes these values for every role that ` &&
                                 `contains the application. Reversible: SU24, delete the values.`
      WHEN 'SU24_UPDATE'    THEN `Via the app deployer: the SU24 values of objects of the installation descriptor differ ` &&
                                 `from the system - written again from the descriptor (CL_SU2X_API, P_TRKORR); objects ` &&
                                 `only in SU24 stay. Roles take the new values with their next merge. Reversible: SU24.`
      WHEN 'SU24_WAITING'   THEN `Hint only: the application has no hash yet (USOBHASH) - it appears after the service ` &&
                                 `binding is activated; the next run writes the SU24 values.`
      WHEN 'GW_CACHE'       THEN `After a pull or uninstall the kit clears the gateway cache (SAP report ` &&
                                 `/IWFND/R_MED_CACHE_CLEANUP, like transaction /IWFND/CACHE_CLEANUP) and recalculates the ` &&
                                 `UI5 app index of the apps (/UI5/APP_INDEX_CALCULATE). Otherwise the hub may still know the ` &&
                                 `old service groups and the apps fail with "Failed to load UI5 component". No objects ` &&
                                 `change, nothing to transport; in follow-on systems do the same after the import.`
      WHEN 'LP_BROKEN_REF'  THEN `Hint only: business catalogs (role administration) reference tiles ` &&
                                 `or target mappings of the technical catalog that no longer exist - after an uninstall ` &&
                                 `and a new installation of apps that an older kit had created with random IDs (today ` &&
                                 `the IDs are stable), or after apps were changed by hand. The kit repairs only the ` &&
                                 `business catalog P_BCAT of this client (P_LPBAS/P_LPUSR: BCAT_UPDATE of the app deployer, ` &&
                                 `local); for the others ` &&
                                 `in the Launchpad Content Manager remove the broken references and add the apps of the ` &&
                                 `technical catalog again.`
      WHEN 'UNINST_LP_REF'  THEN `Hint only (uninstall): business catalogs reference apps of this technical catalog. The ` &&
                                 `uninstall deletes the apps - until ABAP-PRC is installed again these business catalogs ` &&
                                 `show nothing for them (an open error in the system). A new installation creates the ` &&
                                 `apps with the same IDs (derived from catalog, semantic object and action), so the ` &&
                                 `references work again without changes. Apps created by an older kit had random IDs: ` &&
                                 `their references stay broken (see LP_BROKEN_REF).`
      WHEN 'CONTENT'        THEN `Hint only: which service bindings and job catalogs below the root package have ` &&
                                 `deployment data in the installation descriptor (keys apps and jobCatalogs: launchpad ` &&
                                 `app, SU24 values) - read the descriptor to see what is created. Catalog titles come ` &&
                                 `from the installation descriptor (launchpad.catalogs).`
      WHEN 'CONTENT_ERROR'  THEN `Hint only: content of the installation descriptor cannot be created, e.g. an app in a ` &&
                                 `missing catalog that the descriptor does not name (launchpad.catalogs), or the app ` &&
                                 `deployer reports invalid content. Its content is not created - correct the descriptor.`
      WHEN 'UNINST_AIK'     THEN `CRITICAL: deletes package ZAIK of earlier kit versions - the contract of the former ` &&
                                 `BAdI deployment descriptors (enhancement spot ZAIK_DEPLOYMENT_DESCRIPTORS, interfaces ` &&
                                 `ZIF_AIK_*), no longer needed: the deployment data comes from the installation ` &&
                                 `descriptor. Only offered when nothing outside ZAIK uses it (BAdI implementations of ` &&
                                 `the spot, references to ZIF_AIK_*); otherwise a hint that names the users - remove ` &&
                                 `those first. Same steps as an uninstall of a repository: abapGit purge of the ` &&
                                 `objects (or the abapGit delete passes if ZAIK is not registered), deletion of the ` &&
                                 `empty package (TADIR entries with deletion flag of the open request removed ` &&
                                 `directly) and of the abapGit registration (local). The deletions are recorded in ` &&
                                 `P_TRKORR - a transport deletes ZAIK in the follow-on systems too. Long-term: the ` &&
                                 `projects no longer depend on any object of the kit. Not reversible ` &&
                                 `except by a new installation from the Git history of abap-installation-kit.`
      WHEN 'UNINST_LP'      THEN `CRITICAL (uninstall): deletes the launchpad apps that the installation descriptor ` &&
                                 `defines for the repository and the catalogs only they use (SAP launchpad API, recorded in ` &&
                                 `P_TRKORR) and the SU24 values of its applications (SU24 API CL_SU2X_API, recorded ` &&
                                 `in P_TRKORR; otherwise they keep its authorization objects alive). Runs before the purge ` &&
                                 `because the service bindings and job catalogs that tie the content to the ` &&
                                 `repository go with it. Apps, SU24 values and catalogs are deleted ` &&
                                 `by the app deployer (ZAIK_APP_DEPLOYER). With P_LPBAS/P_LPUSR the deployer first removes the ` &&
                                 `assignment of P_ROLE to P_USER, the references of the apps in the business catalog ` &&
                                 `P_BCAT (local) and the role P_ROLE if the deployer or the kit created it (comment ` &&
                                 `line; PFCG API, recorded in P_RLTRK). Reversible: new installation.`
      WHEN 'VERIFY_UNIT'    THEN `Check after a real installation (P_VERIFY): ABAP Unit tests of the repository with ` &&
                                 `risk level harmless (SAP API CL_AUCV_TASK). A failed test is an error. Changes nothing; ` &&
                                 `details in ADT or SE80 (run the unit tests of the package).`
      WHEN 'VERIFY_ATC'     THEN `Check after a real installation (P_VERIFY): ATC with the system default check variant ` &&
                                 `(released SAP API CL_SATC_API) for all objects of the repository. Priority 1 findings are ` &&
                                 `a warning: Standard ABAP objects checked with an ABAP Cloud variant report by design. ` &&
                                 `Changes nothing; details in the ATC result list (ADT: ATC Problems, transaction ATC).`
      WHEN 'UNINST_AUTH_KEPT' THEN `Hint only (uninstall): these authorization objects of the repository stay because a ` &&
                                 `role or SU24 values outside the repositories use them - deleting them would break those ` &&
                                 `roles. They go with the next uninstall once the roles no longer use them (PFCG; the ` &&
                                 `role P_ROLE of the deployer or the kit with P_LPBAS/P_LPUSR). A new installation takes them over.`
      WHEN 'ROLE_UPDATE'    THEN `Via the app deployer, step Basis (only with P_LPBAS/P_LPUSR): creates the PFCG role P_ROLE ` &&
                                 `(comment line marks it as created by the deployer) or extends an existing role (except SAP roles): ` &&
                                 `technical catalog(s) into the menu (as SAP does with SAP_*_TCR_T roles), authorizations from the SU24 ` &&
                                 `default values merged with the existing ones, no * (fields without default value stay open), profile ` &&
                                 `generated - PFCG APIs (PRGN_*, CL_PFCG_MENU_MODIFY), recorded in P_RLTRK if given (roles have no ` &&
                                 `package). Long-term: users of the role can start the apps. Reversible: uninstall or PFCG.`
      WHEN 'ROLE_MISSING'   THEN `Hint only (app deployer): the role does not exist and its option "create if missing" is off.`
      WHEN 'ROLE_WAITING'   THEN `Hint only (app deployer, P_LPBAS/P_LPUSR): the technical catalog does not exist yet - the role ` &&
                                 `takes it once it exists; run again after LP_CATALOG.`
      WHEN 'ROLE_FOREIGN'   THEN `Hint only (app deployer, P_LPBAS/P_LPUSR): P_ROLE is an SAP role (SAP_*, SAP namespace) - never ` &&
                                 `changed. Copy it to the customer namespace and use the copy as P_ROLE.`
      WHEN 'ROLE_OPEN'      THEN `Hint only (app deployer, P_LPBAS/P_LPUSR): the role has fields without a value (SU24 has no ` &&
                                 `default value, e.g. which processes a monitoring app shows). Nothing is filled with * - maintain ` &&
                                 `them in PFCG; until then the role grants nothing for that field.`
      WHEN 'BCAT_UPDATE'    THEN `Via the app deployer, step Basis (only with P_LPBAS/P_LPUSR and P_BCAT): creates the business ` &&
                                 `catalog P_BCAT if missing and adds a reference to every tile and target mapping of the technical ` &&
                                 `catalog(s); references to apps that no longer exist are removed, other entries stay. SAP's page builder ` &&
                                 `API /UI2/CL_PB_API_CATALOG_PUB (customizing layer). LOCAL: only this client, no package, NOT transported, ` &&
                                 `no request - repeat in every client and system (or Launchpad Content Manager /UI2/FLPCM_CUST). Roles that ` &&
                                 `contain P_BCAT show the apps. Uninstall (UNINST_LP) removes the references of the apps. Reversible: ` &&
                                 `/UI2/FLPCM_CUST.`
      WHEN 'BCAT_MISSING'   THEN `Hint only (app deployer): the business catalog does not exist and its option "create if ` &&
                                 `missing" is off.`
      WHEN 'BCAT_FOREIGN'   THEN `Hint only (app deployer, P_LPBAS/P_LPUSR): P_BCAT exists as cross-client business catalog ` &&
                                 `(configuration layer). The page builder API records such a change only with a dialog, so it is not ` &&
                                 `changed: add the apps of the technical catalog(s) in /UI2/FLPCM_CONF.`
      WHEN 'USER_ASSIGN'    THEN `Via the app deployer, step My user (only with P_LPUSR): assigns P_ROLE to P_USER (adds it, ` &&
                                 `other roles stay; PRGN_RFC_ADD_USERS), user comparison for the role (RHAUTUPD_NEW, like PFUD) and clears ` &&
                                 `the launchpad cache of the user. Only for a role the deployer or the kit created. Changes the ` &&
                                 `authorizations of that user, only in this client. Reversible: uninstall or SU01/PFCG.`
      WHEN 'USER_WAITING'   THEN `Hint only (app deployer, P_LPUSR): the role does not exist yet - it is created by ` &&
                                 `ROLE_UPDATE, then run again.`
      WHEN 'NO_AUTH'        THEN `Hint only (app deployer): the user running the kit lacks authorizations that SAP's APIs of ` &&
                                 `one deployer step check (named in the row) - the step is skipped. Ask the role administration for them ` &&
                                 `or let it run the step (with the deployer on its own or the kit).`
      WHEN 'CAT_MISSING'    THEN `Hint only (app deployer): the technical catalog does not exist and its option "create if ` &&
                                 `missing" is off - not created by the kit itself.`
      WHEN 'LANG_DASH'      THEN `CRITICAL: sets the ABAP language version directly in the DDIC table (no SAP API for ` &&
                                 `this repair). Not transported by itself: activate the object afterwards so that a ` &&
                                 `request carries it, or repeat the repair in every system. Reversible only by the same direct change.`
      WHEN 'DRAFT_NOTADIR'  THEN `CRITICAL: deletes the rows of a source without TADIR entry directly from its tables ` &&
                                 `(ADT cannot delete it). The data is gone, nothing is transported - repeat in every system ` &&
                                 `where it occurs. Not reversible (pull the object again if it was needed).`
      WHEN 'G4BA_NOHASH'    THEN `CRITICAL: deletes a service group created by table copy (no USOBHASH) directly from its ` &&
                                 `tables; activating the binding creates it again properly. Not transported; not reversible.`
      WHEN 'UNINST_JOB'     THEN `CRITICAL (uninstall): deletes the scheduled jobs (status scheduled or released) that run ` &&
                                 `code of the repository: application jobs of its job catalogs with SAP's API ` &&
                                 `CL_APJ_RT_API=>CANCEL_JOB, other jobs with a step that runs one of its programs with ` &&
                                 `BP_JOB_DELETE. Runs before the purge, which deletes the catalogs and programs (the jobs ` &&
                                 `would fail); afterwards it resets SAP's APJ design-time buffer of the session ` &&
                                 `(CL_APJ_DT_CONTROLLER=>RESET), otherwise the purge cannot delete the job catalogs in ` &&
                                 `the same run. Jobs are local to the system and client, nothing is transported - repeat ` &&
                                 `the uninstall in every system. Finished jobs stay (SAP's job reorganization removes them). ` &&
                                 `Not reversible: schedule the jobs again after a new installation.`
      WHEN 'UNINST_JOB_RUN' THEN `Hint only (uninstall): jobs that run code of the repository are active. The uninstall ` &&
                                 `of the repository waits - deleting their code would break them. Start the uninstall ` &&
                                 `again when SM37 shows them finished.`
      WHEN 'UNINST_APPLOG'  THEN `CRITICAL (uninstall): deletes the application logs (SLG1) of the log objects of the ` &&
                                 `repository in this client (BAL_DB_DELETE). Runs before the purge, which deletes the ` &&
                                 `log objects. Logs are data, nothing is transported - other clients and systems keep ` &&
                                 `theirs (uninstall there or delete them with SLG2). Not reversible.`
      WHEN 'UNINST_OBJ'     THEN `CRITICAL: deletes all objects of the repository incl. table data (abapGit purge, ` &&
                                 `recorded in P_TRKORR - a transport deletes them in the follow-on systems too). Leftover ` &&
                                 `directory entries without object and the deletion flags of the open request are removed ` &&
                                 `directly, so a new installation starts clean. Not reversible except by a new installation.`
      WHEN 'UNINST_PKG'     THEN `CRITICAL: deletes the empty packages (abapGit API, recorded). Before that, TADIR entries ` &&
                                 `with deletion flag of the open request are removed directly - the request keeps the deletion. ` &&
                                 `Reversible by a new installation.`
      WHEN 'UNINST_REPO'    THEN `CRITICAL: removes the abapGit registration (local, not transported). Reversible: register again.`
      ELSE `` ).
  ENDMETHOD.


  METHOD find_orphan_tadir.
    LOOP AT primary_tables( ) INTO DATA(ls_primary).
      LOOP AT select_tadir( ls_primary-object ) INTO DATA(ls_tadir).
        IF object_exists( i_object = ls_primary-object i_name = ls_tadir-obj_name
                          i_table  = ls_primary-table  i_field = ls_primary-field ) = abap_false.
          " locked in an open request (e.g. the deletion of the object is recorded there): the entry
          " cannot be deleted before the release - a hint, the first run after the release removes it
          SELECT SINGLE h~trkorr, h~strkorr FROM e071 AS e INNER JOIN e070 AS h ON h~trkorr = e~trkorr
            WHERE e~pgmid = 'R3TR' AND e~object = @ls_primary-object AND e~obj_name = @ls_tadir-obj_name
              AND h~trstatus IN ( 'D', 'L' )
            INTO @DATA(ls_lock).
          IF sy-subrc = 0.
            add( i_kind = c_git i_category = 'ORPHAN_TADIR' i_object = ls_primary-object
                 i_name = ls_tadir-obj_name i_devclass = ls_tadir-devclass
                 i_info = |No object in { ls_primary-table }, TADIR entry locked in open request | &&
                          |{ COND #( WHEN ls_lock-strkorr IS NOT INITIAL THEN ls_lock-strkorr ELSE ls_lock-trkorr ) } | &&
                          |(records the deletion): removed by the first run after the release| ).
          ELSE.
            add( i_kind = c_git i_category = 'ORPHAN_TADIR' i_object = ls_primary-object
                 i_name = ls_tadir-obj_name i_devclass = ls_tadir-devclass
                 i_info = |No object in { ls_primary-table }: the TADIR entry is left over and blocks new imports | &&
                          |with this name|
                 i_action = 'Delete TADIR entry' ).
          ENDIF.
          CLEAR ls_lock.
        ENDIF.
      ENDLOOP.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_drafts_without_tadir.
    LOOP AT primary_tables( ) INTO DATA(ls_primary)
         WHERE object = 'DDLS' OR object = 'DCLS' OR object = 'DDLX' OR object = 'SRVD' OR object = 'SRVB'.
      LOOP AT table_names( i_table = ls_primary-table i_field = ls_primary-field ) INTO DATA(lv_name).
        IF tadir_exists( i_object = ls_primary-object i_name = lv_name ) = abap_false.
          add( i_kind = c_git i_category = 'DRAFT_NOTADIR' i_object = ls_primary-object i_name = lv_name
               i_info = |Source in { ls_primary-table } without TADIR entry: ADT can neither open nor delete it|
               i_action = 'Delete source' ).
        ENDIF.
      ENDLOOP.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_no_package.
    CHECK s_pref[] IS NOT INITIAL.
    SELECT t~object, t~obj_name, t~devclass
      FROM tadir AS t
      LEFT OUTER JOIN tdevc AS d ON d~devclass = t~devclass
      WHERE t~pgmid    = 'R3TR'
        AND t~object   <> 'DEVC'
        AND t~obj_name IN @s_pref
        AND t~delflag  = @space
        AND t~devclass NOT LIKE '$%'
        AND d~devclass IS NULL
      INTO TABLE @DATA(lt_rows).
    LOOP AT lt_rows INTO DATA(ls_row).
      add( i_kind = c_git i_category = 'NO_PACKAGE' i_object = ls_row-object i_name = ls_row-obj_name
           i_devclass = ls_row-devclass
           i_info = COND string( WHEN ls_row-devclass IS INITIAL
                                 THEN `No package: no software component, transport or abapGit folder`
                                 ELSE |Package { ls_row-devclass } does not exist: the object is outside every repository| )
           i_action = COND string( WHEN p_target IS NOT INITIAL THEN |Move to { p_target }| ) ).
    ENDLOOP.
  ENDMETHOD.


  METHOD find_language_dash.
    DATA(lt_checks) = VALUE string_table( ( `DD02L;TABNAME;TABL` ) ( `DDDDLSRC;DDLNAME;DDLS` ) ).
    LOOP AT lt_checks INTO DATA(lv_check).
      SPLIT lv_check AT ';' INTO DATA(lv_table) DATA(lv_field) DATA(lv_object).
      LOOP AT table_names( i_table = CONV #( lv_table ) i_field = CONV #( lv_field )
                           i_extra = ` AND ABAP_LANGUAGE_VERSION = '-'` ) INTO DATA(lv_name).
        add( i_kind = c_git i_category = 'LANG_DASH' i_object = CONV #( lv_object ) i_name = lv_name
             i_info = |Language version '-' in { lv_table } (abapGit "Ignore"): cannot be activated or deleted|
             i_action = |Set language version '{ p_langv }'| ).
      ENDLOOP.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_worklist.
    SELECT DISTINCT object, obj_name FROM dwinactiv
      WHERE object IN ( 'DDLS', 'DCLS', 'DDLX', 'SRVD', 'SRVB', 'BDEF', 'TABL', 'DTEL', 'DOMA', 'PROG', 'CLAS', 'INTF' )
      INTO TABLE @DATA(lt_rows).
    LOOP AT lt_rows INTO DATA(ls_row).
      DATA(lv_name) = CONV sobj_name( ls_row-obj_name ).
      CHECK in_set( lv_name ) = abap_true.
      IF tadir_exists( i_object = ls_row-object i_name = lv_name ) = abap_false.
        add( i_kind = c_git i_category = 'WORKLIST' i_object = ls_row-object i_name = lv_name
             i_info = `In the inactive worklist, but no TADIR entry: every mass activation stumbles over it`
             i_action = 'Remove from worklist' ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_g4ba_without_hash.
    LOOP AT select_tadir( 'G4BA' ) INTO DATA(ls_g4ba).
      DATA(lv_hash) = abap_false.
      SELECT SINGLE @abap_true FROM usobhash
        WHERE pgmid = 'R3TR' AND object = 'G4BA' AND obj_name = @ls_g4ba-obj_name
        INTO @lv_hash.
      IF lv_hash = abap_false
         AND object_exists( i_object = 'G4BA' i_name = ls_g4ba-obj_name
                            i_table = '/IWBEP/I_V4_MSGR' i_field = 'GROUP_ID' ) = abap_true.
        add( i_kind = c_git i_category = 'G4BA_NOHASH' i_object = 'G4BA' i_name = ls_g4ba-obj_name
             i_devclass = ls_g4ba-devclass
             i_info = `No USOBHASH (G4BA from a table copy): SU24 does not find the service. Activate the SRVB afterwards`
             i_action = 'Delete G4BA' ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_orphan_locks.
    SELECT trkorr, object, lokey FROM tlock
      WHERE lokey LIKE 'Z%' OR lokey LIKE 'Y%' OR lokey LIKE '/%'
      INTO TABLE @DATA(lt_locks).
    LOOP AT lt_locks INTO DATA(ls_lock).
      " base name: lock keys are padded with null bytes and may carry suffixes (sub-object, ADIR, ...)
      DATA(lv_key) = CONV string( ls_lock-lokey ).
      FIND FIRST OCCURRENCE OF REGEX `^[A-Z0-9_/]+` IN lv_key MATCH LENGTH DATA(lv_len).
      CHECK sy-subrc = 0.
      DATA(lv_base) = substring( val = lv_key len = lv_len ).
      DATA(lv_name) = CONV sobj_name( lv_base ).
      CHECK in_set( lv_name ) = abap_true.
      SELECT trkorr FROM e070
        WHERE trkorr = @ls_lock-trkorr OR strkorr = @ls_lock-trkorr
        INTO TABLE @DATA(lt_requests).
      DATA(lv_found) = abap_false.
      IF lt_requests IS NOT INITIAL.
        " any object type: the request may hold the object as R3TR or as LIMU sub-object
        DATA(lv_like) = |{ lv_base }%|.
        SELECT obj_name FROM e071
          FOR ALL ENTRIES IN @lt_requests
          WHERE trkorr = @lt_requests-trkorr AND obj_name LIKE @lv_like
          INTO TABLE @DATA(lt_e071).
        lv_found = boolc( lt_e071 IS NOT INITIAL ).
      ENDIF.
      IF lv_found = abap_false.
        add( i_kind = c_git i_category = 'LOCK_ORPHAN' i_object = ls_lock-object i_name = lv_name
             i_info = |Locked in { ls_lock-trkorr } without entry in the request: blocks moving and deleting. Release the request| ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_srvb_without_g4ba.
    LOOP AT select_tadir( 'SRVB' ) INTO DATA(ls_srvb).
      CHECK object_exists( i_object = 'SRVB' i_name = ls_srvb-obj_name
                           i_table = 'SRVB_HEAD' i_field = 'SRVB_NAME' ) = abap_true.
      IF object_exists( i_object = 'G4BA' i_name = ls_srvb-obj_name
                        i_table = '/IWBEP/I_V4_MSGR' i_field = 'GROUP_ID' ) = abap_false.
        add( i_kind = c_follow i_category = 'SRVB_NO_G4BA' i_object = 'SRVB' i_name = ls_srvb-obj_name
             i_devclass = ls_srvb-devclass
             i_info = `Service binding not activated: no service group, the service cannot be published and SU24 does not find it`
             i_action = 'To worklist (then activate)' ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_g4ba_not_published.
    DATA lv_count TYPE i.
    LOOP AT select_tadir( 'G4BA' ) INTO DATA(ls_g4ba).
      CHECK object_exists( i_object = 'G4BA' i_name = ls_g4ba-obj_name
                           i_table = '/IWBEP/I_V4_MSGR' i_field = 'GROUP_ID' ) = abap_true.
      DATA(lv_where) = |GROUP_ID = '{ ls_g4ba-obj_name }'|.
      TRY.
          SELECT COUNT(*) FROM ('/IWFND/C_V4_MSGR') WHERE (lv_where) INTO @lv_count.
        CATCH cx_sy_dynamic_osql_error.
          CONTINUE.
      ENDTRY.
      IF lv_count = 0.
        add( i_kind = c_follow i_category = 'G4BA_NOPUBL' i_object = 'G4BA' i_name = ls_g4ba-obj_name
             i_devclass = ls_g4ba-devclass
             i_info = `Service group not published: the app gets no data. /IWFND/V4_ADMIN, Publish Service Groups, alias LOCAL` ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_su24_empty.
    " registered applications (USOBHASH) of the object set without SU24 values
    DATA(ls_content) = content( ).
    DATA(lt_apps) = VALUE tt_tadir( ).
    INSERT LINES OF select_tadir( 'G4BA' ) INTO TABLE lt_apps.
    INSERT LINES OF select_tadir( 'SAJC' ) INTO TABLE lt_apps.
    LOOP AT lt_apps INTO DATA(ls_app).
      SELECT SINGLE name, type FROM usobhash
        WHERE pgmid = 'R3TR' AND object = @ls_app-object AND obj_name = @ls_app-obj_name
        INTO @DATA(ls_hash).
      CHECK sy-subrc = 0.
      " defined in the installation descriptor: SU24_MISSING repairs it
      CHECK NOT line_exists( ls_content-su24[ object = CONV string( ls_app-object )
                                              name   = CONV string( ls_app-obj_name ) ] ).
      SELECT SINGLE @abap_true FROM usobx_c
        WHERE name = @ls_hash-name AND type = @ls_hash-type
        INTO @DATA(lv_values).
      IF lv_values = abap_false.
        add( i_kind = c_follow i_category = 'SU24_EMPTY' i_object = ls_app-object i_name = ls_app-obj_name
             i_devclass = ls_app-devclass
             i_info = |No SU24 default values in the repository (hash { ls_hash-name }): the app works, but a role | &&
                      |built from it gets no authorization proposals - the role administration maintains them by hand| ).
      ENDIF.
      CLEAR lv_values.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_app_auth.
    " read only: per application (service group, job catalog) what it needs - S_START for the
    " application and the SU24 proposals ('Y'), each activity on its own - and whether
    " P_USER has it. The kit maintains no roles: missing values become a request for the Basis
    DATA(lv_user) = COND xubname( WHEN p_user IS INITIAL THEN sy-uname ELSE p_user ).
    DATA(lt_apps) = VALUE tt_tadir( ).
    INSERT LINES OF select_tadir( 'G4BA' ) INTO TABLE lt_apps.
    INSERT LINES OF select_tadir( 'SAJC' ) INTO TABLE lt_apps.
    DATA lt_objects TYPE SORTED TABLE OF string WITH UNIQUE KEY table_line.
    DATA(lv_count) = 0.
    LOOP AT lt_apps INTO DATA(ls_app).
      SELECT SINGLE name, type FROM usobhash
        WHERE pgmid = 'R3TR' AND object = @ls_app-object AND obj_name = @ls_app-obj_name
        INTO @DATA(ls_hash).
      CHECK sy-subrc = 0.
      DATA(lv_needed)  = ``.
      DATA(lv_missing) = ``.
      " start authorization: S_START R3TR <type> <name> - for OData V4 service groups always (PFCG
      " derives it, seen 2023), for job catalogs when SU24 lists S_START
      SELECT SINGLE @abap_true FROM usobx_c
        WHERE name = @ls_hash-name AND type = @ls_hash-type AND object = 'S_START'
        INTO @DATA(lv_start_in_su24).
      IF ls_app-object = 'G4BA' OR lv_start_in_su24 = abap_true.
        lv_needed = |S_START AUTHOBJTYP={ ls_app-object } AUTHOBJNAM={ ls_app-obj_name }|.
        IF user_has( i_user = lv_user i_object = 'S_START'
                     i_field1 = 'AUTHOBJTYP' i_value1 = CONV #( ls_app-object )
                     i_field2 = 'AUTHOBJNAM' i_value2 = ls_app-obj_name ) = abap_false.
          lv_missing = lv_needed.
          INSERT `S_START` INTO TABLE lt_objects.
        ENDIF.
      ENDIF.
      CLEAR lv_start_in_su24.

      SELECT t~object, t~field, t~low FROM usobx_c AS x
        INNER JOIN usobt_c AS t ON t~name = x~name AND t~type = x~type AND t~object = x~object
        WHERE x~name = @ls_hash-name AND x~type = @ls_hash-type AND x~okflag = 'Y' AND t~low <> @space
        ORDER BY t~object, t~field, t~low
        INTO TABLE @DATA(lt_values).
      LOOP AT lt_values INTO DATA(ls_value) GROUP BY ls_value-object INTO DATA(lv_auth_object).
        " activities one by one; of the other fields the first value (fields without proposal
        " are not checked, as PFCG leaves them open)
        DATA lt_actvt TYPE STANDARD TABLE OF ust12-von WITH EMPTY KEY.
        DATA lv_field2 TYPE ust12-field.
        DATA lv_value2 TYPE ust12-von.
        CLEAR: lt_actvt, lv_field2, lv_value2.
        DATA(lv_text) = CONV string( lv_auth_object ).
        LOOP AT GROUP lv_auth_object INTO DATA(ls_member).
          IF ls_member-field = 'ACTVT'.
            APPEND ls_member-low TO lt_actvt.
          ELSEIF lv_field2 IS INITIAL.
            lv_field2 = ls_member-field.
            lv_value2 = ls_member-low.
          ENDIF.
          lv_text = |{ lv_text } { ls_member-field }={ ls_member-low }|.
        ENDLOOP.
        IF lt_actvt IS INITIAL.
          APPEND INITIAL LINE TO lt_actvt.
        ENDIF.
        DATA(lv_ok) = abap_true.
        LOOP AT lt_actvt INTO DATA(lv_actvt).
          IF user_has( i_user = lv_user i_object = lv_auth_object
                       i_field1 = COND #( WHEN lv_actvt IS NOT INITIAL THEN 'ACTVT' ) i_value1 = lv_actvt
                       i_field2 = lv_field2 i_value2 = lv_value2 ) = abap_false.
            lv_ok = abap_false.
          ENDIF.
        ENDLOOP.
        lv_needed = |{ lv_needed }{ COND string( WHEN lv_needed IS NOT INITIAL THEN `; ` ) }{ lv_text }|.
        IF lv_ok = abap_false.
          lv_missing = |{ lv_missing }{ COND string( WHEN lv_missing IS NOT INITIAL THEN `; ` ) }{ lv_text }|.
          INSERT CONV string( lv_auth_object ) INTO TABLE lt_objects.
        ENDIF.
      ENDLOOP.

      add( i_kind = c_follow i_category = 'APP_AUTH' i_object = ls_app-object i_name = ls_app-obj_name
           i_devclass = ls_app-devclass
           i_ok = xsdbool( lv_missing IS INITIAL )
           i_info = COND string(
                      WHEN lv_needed IS INITIAL
                        THEN |User { lv_user }: nothing to check (no SU24 proposals, see SU24_EMPTY)|
                      WHEN lv_missing IS INITIAL
                        THEN |User { lv_user }: OK, has all authorizations the app needs ({ lv_needed })|
                      ELSE |User { lv_user }: MISSING { lv_missing } - needs: { lv_needed }| ) ).
      IF lv_missing IS NOT INITIAL.
        lv_count += 1.
      ENDIF.
    ENDLOOP.

    IF lv_count > 0.
      DATA(lv_objects) = concat_lines_of( table = lt_objects sep = `, ` ).
      add( i_kind = c_follow i_category = 'AUTH_REQUEST' i_object = 'USER' i_name = CONV #( lv_user )
           i_info = |Request to the role administration: user { lv_user } lacks { lv_objects } | &&
                    |for { lv_count } application(s). Simplest: add the | &&
                    |services and job catalogs to the role menu (PFCG proposes the SU24 values). Values: APP_AUTH| ).
    ENDIF.
  ENDMETHOD.


  METHOD user_has.
    " standard check for any user; for oneself the plain AUTHORITY-CHECK, for another user
    " SU_RAUTH_CHECK_FOR_USER (needs S_RFC). Authorized = exception USER_IS_AUTHORIZED
    CALL FUNCTION 'AUTHORITY_CHECK'
      EXPORTING
        user                = i_user
        object              = i_object
        field1              = i_field1
        value1              = i_value1
        field2              = i_field2
        value2              = i_value2
      EXCEPTIONS
        user_dont_exist     = 1
        user_is_authorized  = 2
        user_not_authorized = 3
        user_is_locked      = 4
        OTHERS              = 5.
    r = xsdbool( sy-subrc = 2 ).
  ENDMETHOD.


  METHOD read_descriptors.
    " deployment data of the whole installation, read once per run - an uninstall reads it before
    " anything is deleted: every service binding (key apps) and application job catalog (key
    " jobCatalogs) of the installation descriptor that exists below the root package
    DATA lr_tree   TYPE RANGE OF devclass.
    DATA ls_result TYPE ty_c_descriptor.

    CHECK mv_desc_read = abap_false.
    mv_desc_read = abap_true.
    lr_tree = VALUE #( FOR lv_pack IN root_tree( ) WHERE ( table_line IS NOT INITIAL )
                       ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    CHECK lr_tree IS NOT INITIAL.

    " service bindings first, then job catalogs
    SELECT object, obj_name, devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object IN ( 'SRVB', 'SAJC' ) AND devclass IN @lr_tree AND delflag = @space
      ORDER BY object DESCENDING, obj_name
      INTO TABLE @DATA(lt_objects).
    LOOP AT lt_objects INTO DATA(ls_object).
      CLEAR ls_result.
      IF ls_object-object = 'SRVB'.
        READ TABLE lcl_descriptor=>gs-apps INTO DATA(ls_app)
             WITH KEY service_binding = CONV string( ls_object-obj_name ).
        CHECK sy-subrc = 0.
        MOVE-CORRESPONDING ls_app-launchpad_app TO ls_result-launchpad_app EXPANDING NESTED TABLES.
        MOVE-CORRESPONDING ls_app-su24 TO ls_result-su24 EXPANDING NESTED TABLES.
      ELSE.
        READ TABLE lcl_descriptor=>gs-job_catalogs INTO DATA(ls_job)
             WITH KEY job_catalog = CONV string( ls_object-obj_name ).
        CHECK sy-subrc = 0.
        MOVE-CORRESPONDING ls_job-su24 TO ls_result-su24 EXPANDING NESTED TABLES.
      ENDIF.
      APPEND VALUE #( object     = ls_object-object
                      obj_name   = ls_object-obj_name
                      devclass   = ls_object-devclass
                      descriptor = ls_result ) TO mt_descriptors.
    ENDLOOP.
  ENDMETHOD.


  METHOD content.
    " content of the whole installation, read once per run
    IF mv_content_read = abap_true.
      rs = ms_content.
      RETURN.
    ENDIF.
    mv_content_read = abap_true.
    content_of( EXPORTING i_root    = content_root( )
                IMPORTING es_content = ms_content
                          e_sources  = mv_content_sources
                          e_error    = mv_content_error ).
    rs = ms_content.
  ENDMETHOD.


  METHOD content_of.
    " content in the package tree I_ROOT (whole installation or one repository): apps and SU24
    " values of the installation descriptor for the objects there; technical catalogs of the
    " installation descriptor that these apps use - for a part of the installation only catalogs no
    " app outside the part uses (an uninstall of the demos must not delete the catalog of the core)
    CLEAR: es_content, e_sources, e_error.
    DATA lr_tree TYPE RANGE OF devclass.
    read_descriptors( ).
    lr_tree = VALUE #( FOR lv_pack IN subtree( i_root ) WHERE ( table_line IS NOT INITIAL )
                       ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    CHECK lr_tree IS NOT INITIAL.
    LOOP AT mt_descriptors INTO DATA(ls_object) WHERE devclass IN lr_tree.
      IF ls_object-descriptor-launchpad_app-semantic_object IS NOT INITIAL OR ls_object-descriptor-launchpad_app-catalog IS NOT INITIAL.
        APPEND ls_object-descriptor-launchpad_app TO es_content-apps.
      ENDIF.
      IF ls_object-descriptor-su24-object IS NOT INITIAL.
        APPEND ls_object-descriptor-su24 TO es_content-su24.
      ENDIF.
      e_sources = |{ e_sources }{ COND string( WHEN e_sources IS NOT INITIAL THEN `, ` ) }| &&
                  |{ ls_object-object } { ls_object-obj_name }|.
    ENDLOOP.
    LOOP AT es_content-apps INTO DATA(ls_app) WHERE catalog IS NOT INITIAL.
      CHECK NOT line_exists( es_content-catalogs[ id = ls_app-catalog ] ).
      READ TABLE lcl_descriptor=>gs-launchpad-catalogs INTO DATA(ls_catalog) WITH KEY id = ls_app-catalog.
      IF sy-subrc <> 0.
        " titles unknown: an error only if the catalog is missing in the system as well
        SELECT SINGLE @abap_true FROM sui_tm_mm_cat WHERE id = @ls_app-catalog INTO @DATA(lv_cat_exists).
        IF sy-subrc <> 0.
          e_error = |{ e_error }Catalog { ls_app-catalog } of app { ls_app-ui5_app_id } is missing and not in the | &&
                    |installation descriptor (launchpad.catalogs) - not created. |.
        ENDIF.
        CLEAR lv_cat_exists.
        CONTINUE.
      ENDIF.
      DATA(lv_shared) = abap_false.
      LOOP AT mt_descriptors INTO DATA(ls_other) WHERE devclass NOT IN lr_tree.
        " descriptors are read once per run: one of a repository uninstalled meanwhile does not count
        IF ls_other-descriptor-launchpad_app-catalog = ls_app-catalog AND package_exists( ls_other-devclass ) = abap_true.
          lv_shared = abap_true.
          EXIT.
        ENDIF.
      ENDLOOP.
      CHECK lv_shared = abap_false.
      APPEND CORRESPONDING #( ls_catalog ) TO es_content-catalogs.
    ENDLOOP.
    " uninstall of the whole installation: catalogs of the installation descriptor that are left
    " (e.g. no app of the last repository pointed to them any more) go with the root tree
    IF p_uninst = abap_true AND i_root = p_all.
      LOOP AT lcl_descriptor=>gs-launchpad-catalogs INTO ls_catalog.
        CHECK NOT line_exists( es_content-catalogs[ id = ls_catalog-id ] ).
        APPEND CORRESPONDING #( ls_catalog ) TO es_content-catalogs.
      ENDLOOP.
    ENDIF.
  ENDMETHOD.



  METHOD lp_leftovers.
    " launchpad content and SU24 values of a repository that still exist (role and business catalog of
    " P_LPBAS/P_LPUSR: the deployer's step Basis decides, UNINST_LP runs it)
    content_of( EXPORTING i_root = i_package IMPORTING es_content = DATA(ls_content) ).
    DATA(lv_apps) = 0.
    LOOP AT ls_content-apps INTO DATA(ls_app).
      SELECT SINGLE @abap_true FROM sui_tm_mm_app
        WHERE cat_id = @ls_app-catalog AND sem_obj = @ls_app-semantic_object AND sem_act = @ls_app-action
        INTO @DATA(lv_app).
      IF sy-subrc = 0.
        lv_apps += 1.
      ENDIF.
      CLEAR lv_app.
    ENDLOOP.
    IF lv_apps > 0.
      r = |{ lv_apps } launchpad app(s)|.
    ENDIF.
    LOOP AT ls_content-catalogs INTO DATA(ls_catalog).
      SELECT SINGLE @abap_true FROM sui_tm_mm_cat WHERE id = @ls_catalog-id INTO @DATA(lv_catalog).
      IF sy-subrc = 0.
        r = |{ r }{ COND string( WHEN r IS NOT INITIAL THEN `, ` ) }catalog { ls_catalog-id }|.
      ENDIF.
      CLEAR lv_catalog.
    ENDLOOP.
    DATA(lv_su24) = lines( su24_leftovers( i_package ) ).
    IF lv_su24 > 0.
      r = |{ r }{ COND string( WHEN r IS NOT INITIAL THEN `, ` ) }SU24 values of { lv_su24 } application(s)|.
    ENDIF.
  ENDMETHOD.


  METHOD su24_leftovers.
    " SU24 values that the installation descriptor defines for the tree (written by SU24_MISSING); on
    " uninstall they go with the launchpad content - otherwise they keep the authorization objects alive
    content_of( EXPORTING i_root = i_package IMPORTING es_content = DATA(ls_content) ).
    LOOP AT ls_content-su24 INTO DATA(ls_su24).
      SELECT SINGLE h~name, h~type FROM usobhash AS h
        INNER JOIN usobx_c AS x ON x~name = h~name AND x~type = h~type
        WHERE h~pgmid = 'R3TR' AND h~object = @ls_su24-object AND h~obj_name = @ls_su24-name
        INTO @DATA(ls_key).
      IF sy-subrc = 0 AND NOT line_exists( rt[ name = ls_key-name type = ls_key-type ] ).
        APPEND VALUE #( name = ls_key-name type = ls_key-type ) TO rt.
      ENDIF.
      CLEAR ls_key.
    ENDLOOP.
  ENDMETHOD.


  METHOD auth_in_use.
    " authorization objects of the tree that a role (PFCG) or SU24 values still use cannot be deleted;
    " their authorization fields stay with them
    CLEAR: et_objects, e_users.
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_tree IN subtree( i_package ) ( sign = 'I' option = 'EQ' low = lv_tree ) ).
    CHECK lr_tree IS NOT INITIAL.
    SELECT object, obj_name FROM tadir
      WHERE pgmid = 'R3TR' AND object IN ('SUSO', 'AUTH', 'APIS') AND devclass IN @lr_tree
        AND delflag = @space
      INTO TABLE @DATA(lt_tadir).
    DATA lt_users  TYPE string_table.
    DATA lt_apps   TYPE string_table.
    DATA lt_fields TYPE string_table.
    LOOP AT lt_tadir INTO DATA(ls_suso) WHERE object = 'SUSO'.
      DATA(lv_object) = CONV xuobject( ls_suso-obj_name ).
      SELECT DISTINCT agr_name FROM agr_1251 WHERE object = @lv_object AND deleted = @space
        INTO TABLE @DATA(lt_roles).
      SELECT DISTINCT name FROM usobx_c WHERE object = @lv_object INTO TABLE @DATA(lt_su24).
      CHECK lt_roles IS NOT INITIAL OR lt_su24 IS NOT INITIAL.
      APPEND |{ ls_suso-obj_name }| TO et_objects.
      LOOP AT lt_roles INTO DATA(lv_role).
        DATA(lv_user) = |role { lv_role-agr_name }|.
        IF NOT line_exists( lt_users[ table_line = lv_user ] ).
          APPEND lv_user TO lt_users.
        ENDIF.
      ENDLOOP.
      LOOP AT lt_su24 INTO DATA(lv_app).
        IF NOT line_exists( lt_apps[ table_line = lv_app-name ] ).
          APPEND |{ lv_app-name }| TO lt_apps.
        ENDIF.
      ENDLOOP.
      SELECT SINGLE * FROM tobj WHERE objct = @lv_object INTO @DATA(ls_tobj).
      DO 10 TIMES.
        DATA(lv_component) = |FIEL{ sy-index }|.
        ASSIGN COMPONENT lv_component OF STRUCTURE ls_tobj TO FIELD-SYMBOL(<lv_field>).
        IF sy-subrc = 0 AND <lv_field> IS NOT INITIAL.
          APPEND |{ <lv_field> }| TO lt_fields.
        ENDIF.
      ENDDO.
      CLEAR ls_tobj.
    ENDLOOP.
    DATA(lt_kept_suso) = et_objects.
    LOOP AT lt_tadir INTO DATA(ls_auth) WHERE object = 'AUTH' OR object = 'APIS'.
      " APIS: release state of an object, name = object name, blanks, object type
      SPLIT ls_auth-obj_name AT space INTO DATA(lv_api_name) DATA(lv_api_rest) ##NEEDED.
      IF ( ls_auth-object = 'AUTH' AND line_exists( lt_fields[ table_line = ls_auth-obj_name ] ) )
      OR ( ls_auth-object = 'APIS' AND ls_auth-obj_name CP '* SUSO' AND line_exists( lt_kept_suso[ table_line = lv_api_name ] ) ).
        APPEND COND string( WHEN ls_auth-object = 'APIS' THEN |{ lv_api_name } (release state)|
                            ELSE |{ ls_auth-obj_name }| ) TO et_objects.
      ENDIF.
    ENDLOOP.
    IF lt_apps IS NOT INITIAL.
      APPEND |SU24 values of { lines( lt_apps ) } application(s) outside the repositories| TO lt_users.
    ENDIF.
    e_users = concat_lines_of( table = lt_users sep = `, ` ).
  ENDMETHOD.


  METHOD delete_lp.
    " before the purge of the repository (its service bindings and job catalogs go with it), all by
    " the app deployer with SAP's APIs: with P_LPBAS/P_LPUSR first its steps My user and Basis (assignment, the
    " role if the deployer or the kit created it, references in P_BCAT; P_RLTRK), then apps, SU24
    " values and catalogs (P_TRKORR)
    DATA(lv_package) = CONV devclass( i_name ).
    DATA(lv_before) = lp_leftovers( lv_package ).
    IF i_test = abap_true.
      r = |Delete { lv_before } (launchpad API, SU24 API), record in { p_trkorr }| &&
          COND string( WHEN p_lpdev = abap_false
                         THEN |; P_LPBAS/P_LPUSR: role { p_role } if the deployer or the kit created it, references | &&
                              |in business catalog { p_bcat } (deployer step Basis)| ).
      RETURN.
    ENDIF.
    content_of( EXPORTING i_root = lv_package IMPORTING es_content = DATA(ls_content) ).
    DATA(lv_errors) = ``.
    DATA(lv_basis_error) = abap_false.

    deployer( EXPORTING is_content = ls_content
                        i_uninst   = abap_true
                        i_test     = abap_false
              IMPORTING et_rows    = DATA(lt_rows)
                        e_error    = DATA(lv_error) ).
    IF lv_error IS NOT INITIAL.
      lv_errors = |{ lv_errors } / { lv_error }|.
    ENDIF.
    LOOP AT lt_rows INTO DATA(ls_row) WHERE failed = abap_true.
      lv_errors = |{ lv_errors } / { ls_row-object } { ls_row-obj_name }: { ls_row-result }|.
      IF ls_row-category = 'UNINST_ROLE' OR ls_row-category = 'UNINST_MENU' OR ls_row-category = 'UNINST_BCAT'
      OR ls_row-category = 'UNINST_USER'.
        lv_basis_error = abap_true.
      ENDIF.
    ENDLOOP.

    DATA(lv_after) = lp_leftovers( lv_package ).
    r = COND #( WHEN lv_after IS INITIAL AND lv_basis_error = abap_false THEN |Deleted: { lv_before }|
                ELSE fail( |ERROR: left { lv_after }{ lv_errors }| ) ).
  ENDMETHOD.


  METHOD tree_jobs.
    " scheduled or running jobs that run code of the package tree: application jobs of its job catalogs
    " (APJ_D_JOB_EXE, read dynamically - older releases have no application jobs) and jobs with a step
    " that runs one of its programs (TBTCP)
    DATA lr_tree TYPE RANGE OF devclass.
    DATA lt_apj_names TYPE STANDARD TABLE OF btcjob WITH EMPTY KEY.
    lr_tree = VALUE #( FOR lv_pkg IN subtree( i_package ) ( sign = 'I' option = 'EQ' low = lv_pkg ) ).
    SELECT obj_name FROM tadir
      WHERE pgmid = 'R3TR' AND object = 'SAJC' AND devclass IN @lr_tree AND delflag = @space
      INTO TABLE @DATA(lt_catalogs).
    IF lt_catalogs IS NOT INITIAL.
      TRY.
          SELECT job_name FROM ('APJ_D_JOB_EXE')
            FOR ALL ENTRIES IN @lt_catalogs
            WHERE job_catalog_entry = @lt_catalogs-obj_name
            INTO TABLE @lt_apj_names.
        CATCH cx_sy_dynamic_osql_error.
          CLEAR lt_apj_names.
      ENDTRY.
    ENDIF.
    IF lt_apj_names IS NOT INITIAL.
      SELECT jobname, jobcount, status FROM tbtco
        FOR ALL ENTRIES IN @lt_apj_names
        WHERE jobname = @lt_apj_names-table_line AND status IN ('P','S','Z','Y','R')
        INTO TABLE @DATA(lt_apj).
      rt = VALUE #( FOR ls_apj IN lt_apj ( jobname = ls_apj-jobname jobcount = ls_apj-jobcount
                                           status = ls_apj-status apj = abap_true ) ).
    ENDIF.
    SELECT obj_name FROM tadir
      WHERE pgmid = 'R3TR' AND object = 'PROG' AND devclass IN @lr_tree AND delflag = @space
      INTO TABLE @DATA(lt_programs).
    IF lt_programs IS NOT INITIAL.
      SELECT o~jobname, o~jobcount, o~status FROM tbtcp AS p
        INNER JOIN tbtco AS o ON o~jobname = p~jobname AND o~jobcount = p~jobcount
        FOR ALL ENTRIES IN @lt_programs
        WHERE p~progname = @lt_programs-obj_name AND o~status IN ('P','S','Z','Y','R')
        INTO TABLE @DATA(lt_classic).
      LOOP AT lt_classic INTO DATA(ls_classic).
        IF NOT line_exists( rt[ jobname = ls_classic-jobname jobcount = ls_classic-jobcount ] ).
          APPEND VALUE #( jobname = ls_classic-jobname jobcount = ls_classic-jobcount status = ls_classic-status )
            TO rt.
        ENDIF.
      ENDLOOP.
    ENDIF.
  ENDMETHOD.


  METHOD tree_log_objects.
    " application log objects (APLO) of the package tree
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_pkg IN subtree( i_package ) ( sign = 'I' option = 'EQ' low = lv_pkg ) ).
    SELECT obj_name FROM tadir
      WHERE pgmid = 'R3TR' AND object = 'APLO' AND devclass IN @lr_tree AND delflag = @space
      INTO TABLE @DATA(lt_objects).
    rt = VALUE #( FOR ls_object IN lt_objects ( sign = 'I' option = 'EQ' low = CONV #( ls_object-obj_name ) ) ).
  ENDMETHOD.


  METHOD delete_jobs.
    " scheduled and released jobs only: running ones make the uninstall wait (UNINST_JOB_RUN)
    DATA(lt_jobs) = tree_jobs( CONV #( i_name ) ).
    DELETE lt_jobs WHERE status = 'R' OR status = 'Y'.
    IF i_test = abap_true.
      r = |Delete { lines( lt_jobs ) } scheduled job(s) (application jobs: CL_APJ_RT_API=>CANCEL_JOB, | &&
          |others: BP_JOB_DELETE)|.
      RETURN.
    ENDIF.
    DATA(lv_errors) = ``.
    LOOP AT lt_jobs INTO DATA(ls_job).
      IF ls_job-apj = abap_true.
        TRY.
            CALL METHOD ('CL_APJ_RT_API')=>('CANCEL_JOB')
              EXPORTING iv_jobname  = ls_job-jobname
                        iv_jobcount = ls_job-jobcount.
          CATCH cx_root INTO DATA(lx_cancel).
            lv_errors = |{ lv_errors } / { ls_job-jobname }: { lx_cancel->get_text( ) }|.
        ENDTRY.
      ELSE.
        CALL FUNCTION 'BP_JOB_DELETE'
          EXPORTING  jobcount = ls_job-jobcount
                     jobname  = ls_job-jobname
          EXCEPTIONS OTHERS   = 1.
        IF sy-subrc <> 0.
          lv_errors = |{ lv_errors } / { ls_job-jobname }: BP_JOB_DELETE failed|.
        ENDIF.
      ENDIF.
    ENDLOOP.
    " CANCEL_JOB leaves the session's APJ design-time controller (a singleton) in scoping mode;
    " the workbench deletion of the job catalogs then fails in this session ("An exception was
    " raised", CM_APJ_DT from CL_APJ_DT_CONTROLLER=>GET_INSTANCE). Resetting the singleton only
    " clears SAP's buffer (no data change); without the method (other release) nothing happens
    IF line_exists( lt_jobs[ apj = abap_true ] ).
      TRY.
          CALL METHOD ('CL_APJ_DT_CONTROLLER')=>('RESET').
        CATCH cx_sy_dyn_call_error.
          " not there in this release: no singleton to reset
      ENDTRY.
    ENDIF.
    DATA(lt_left) = tree_jobs( CONV #( i_name ) ).
    DELETE lt_left WHERE status = 'R' OR status = 'Y'.
    r = COND #( WHEN lt_left IS INITIAL AND lv_errors IS INITIAL THEN |Deleted { lines( lt_jobs ) } scheduled job(s)|
                ELSE fail( |ERROR: { lines( lt_left ) } scheduled job(s) left{ lv_errors }| ) ).
  ENDMETHOD.


  METHOD delete_app_logs.
    " application logs of the log objects of the repository in this client, in packages
    DATA lt_headers TYPE balhdr_t.
    DATA(lr_objects) = tree_log_objects( CONV #( i_name ) ).
    " an empty range would select every log of the client
    IF lr_objects IS INITIAL.
      r = `No log objects`.
      RETURN.
    ENDIF.
    SELECT COUNT(*) FROM balhdr WHERE object IN @lr_objects INTO @DATA(lv_before).
    IF i_test = abap_true.
      r = |Delete { lv_before } application log(s) of { concat_lines_of( table = VALUE string_table(
            FOR ls_obj IN lr_objects ( CONV #( ls_obj-low ) ) ) sep = `, ` ) } in client { sy-mandt } (BAL_DB_DELETE)|.
      RETURN.
    ENDIF.
    DATA(lv_left) = lv_before.
    DO.
      SELECT * FROM balhdr WHERE object IN @lr_objects INTO TABLE @lt_headers UP TO 5000 ROWS.
      IF lt_headers IS INITIAL.
        EXIT.
      ENDIF.
      CALL FUNCTION 'BAL_DB_DELETE'
        EXPORTING  i_t_logs_to_delete = lt_headers
                   i_with_commit_work = abap_true
                   i_package_size     = 1000
        EXCEPTIONS OTHERS             = 1.
      DATA(lv_subrc) = sy-subrc.
      DATA(lv_last) = lv_left.
      SELECT COUNT(*) FROM balhdr WHERE object IN @lr_objects INTO @lv_left.
      IF lv_subrc <> 0 OR lv_left >= lv_last.
        EXIT.
      ENDIF.
    ENDDO.
    r = COND #( WHEN lv_left = 0 THEN |Deleted { lv_before } application log(s) in client { sy-mandt }|
                ELSE fail( |ERROR: { lv_left } of { lv_before } application log(s) left (BAL_DB_DELETE)| ) ).
  ENDMETHOD.


  METHOD find_content.
    " what the installation descriptor defines (apps, jobCatalogs) but the system lacks; created with
    " SAP's APIs (SAFE)
    DATA(ls_content) = content( ).
    IF mv_content_error IS NOT INITIAL.
      add( i_kind = c_install i_category = 'CONTENT_ERROR' i_object = 'DEVC' i_name = CONV #( content_root( ) )
           i_info = mv_content_error ).
    ENDIF.
    IF mv_content_sources IS NOT INITIAL.
      add( i_kind = c_install i_category = 'CONTENT' i_object = 'DEVC' i_name = CONV #( content_root( ) )
           i_ok = xsdbool( mv_content_error IS INITIAL )
           i_info = |{ lines( ls_content-catalogs ) } catalog(s), { lines( ls_content-apps ) } app(s), | &&
                    |{ lines( ls_content-su24 ) } SU24 definition(s) - { lines( mt_descriptors ) } object(s) | &&
                    |from the installation descriptor (apps, jobCatalogs): { mv_content_sources }| ).
    ENDIF.
    " the checks themselves are in the app deployer: a test run of it with the whole content
    CHECK ls_content-catalogs IS NOT INITIAL OR ls_content-apps IS NOT INITIAL OR ls_content-su24 IS NOT INITIAL.
    find_deployer( c_install ).
    deployer( EXPORTING is_content = ls_content
                        i_test     = abap_true
              IMPORTING et_rows    = DATA(lt_rows)
                        e_error    = DATA(lv_error) ).
    IF lv_error IS NOT INITIAL.
      RETURN.   " deployer missing: KIT_UPDATE first, the next round checks the content
    ENDIF.
    LOOP AT lt_rows INTO DATA(ls_row).
      IF ls_row-category = 'CONTENT_ERROR'.
        CHECK mv_content_error IS INITIAL.   " the kit's own check said it already
        add( i_kind = c_install i_category = 'CONTENT_ERROR' i_object = ls_row-object i_name = ls_row-obj_name
             i_info = ls_row-info ).
        CONTINUE.
      ENDIF.
      add( i_kind     = COND #( WHEN ls_row-follow = abap_true THEN c_follow ELSE c_install )
           i_category = ls_row-category
           i_object   = ls_row-object
           i_name     = ls_row-obj_name
           " business catalogs (BCAT_*) are client customizing without package
           i_devclass = COND #( WHEN ( ls_row-object = 'UIAC' OR ls_row-object = 'UIAD' )
                                     AND ls_row-category NP 'BCAT*' THEN p_facnac )
           i_info     = COND string( WHEN ls_row-category = 'LP_CATALOG'
                                     THEN |{ ls_row-info } (defined in { mv_content_sources })|
                                     ELSE ls_row-info )
           i_action   = ls_row-action ).
    ENDLOOP.
  ENDMETHOD.


  METHOD deployer.
    " the app deployer with the content as JSON (SUBMIT, no list); its findings come via memory
    CLEAR: et_rows, e_error.
    DATA(lv_prog) = CONV progname( c_deployer ).
    SELECT SINGLE @abap_true FROM trdir WHERE name = @lv_prog INTO @DATA(lv_exists).
    IF lv_exists = abap_false.
      e_error = |Report { c_deployer } missing - it comes with package { p_kitpkg } (KIT_UPDATE)|.
      RETURN.
    ENDIF.
    DATA(lv_json) = /ui2/cl_json=>serialize( data        = is_content
                                             pretty_name = /ui2/cl_json=>pretty_mode-camel_case
                                             compress    = abap_true ).
    " steps of the deployer: Developer always; with P_LPBAS/P_LPUSR also Basis (role P_ROLE and/or business
    " catalog P_BCAT for the technical catalogs) and My user (P_ROLE for P_USER). The kit creates what is
    " missing (options "create if missing" on)
    DATA(lv_basis) = xsdbool( p_lpdev = abap_false AND is_content-catalogs IS NOT INITIAL
                              AND ( p_role IS NOT INITIAL OR p_bcat IS NOT INITIAL ) ).
    DATA(lv_user)  = xsdbool( p_lpusr = abap_true AND is_content-catalogs IS NOT INITIAL AND p_role IS NOT INITIAL ).
    FREE MEMORY ID c_deployer.
    TRY.
        SUBMIT (lv_prog) WITH p_json   = lv_json
                         WITH p_sdev   = abap_true
                         WITH p_sbas   = lv_basis
                         WITH p_susr   = lv_user
                         WITH p_newcat = abap_true
                         WITH p_facnac = p_facnac
                         WITH p_trkorr = p_trkorr
                         WITH p_role   = p_role
                         WITH p_newrol = abap_true
                         WITH p_rolds  = p_rolds
                         WITH p_rltrk  = p_rltrk
                         WITH p_bcat   = p_bcat
                         WITH p_newbct = abap_true
                         WITH p_user   = p_user
                         WITH p_test   = i_test
                         WITH p_uninst = i_uninst
                         WITH p_item   = i_item
                         WITH p_start  = abap_false
                         WITH p_nodisp = abap_true
                         AND RETURN.
      CATCH cx_root INTO DATA(lx_submit).
        e_error = |{ c_deployer }: { exception_text( lx_submit ) }|.
        RETURN.
    ENDTRY.
    DATA(lv_imported) = abap_false.
    TRY.
        IMPORT rows = et_rows FROM MEMORY ID c_deployer.
        lv_imported = xsdbool( sy-subrc = 0 ).
      CATCH cx_sy_import_mismatch_error.
        " a deployer older than the kit (rows without FAILED)
        CLEAR et_rows.
    ENDTRY.
    IF lv_imported = abap_false.
      e_error = |{ c_deployer } returned no result (older version? pull package { p_kitpkg }, KIT_UPDATE)|.
    ENDIF.
    FREE MEMORY ID c_deployer.
  ENDMETHOD.


  METHOD deployer_item.
    " one finding of the deployer (LP_CATALOG, LP_APP, SU24_MISSING; with P_LPBAS/P_LPUSR ROLE_UPDATE, BCAT_UPDATE,
    " USER_ASSIGN); a test run says what it would do
    deployer( EXPORTING is_content = content( )
                        i_item     = |{ i_category } { i_object } { i_name }|
                        i_test     = i_test
              IMPORTING et_rows    = DATA(lt_rows)
                        e_error    = DATA(lv_error) ).
    IF lv_error IS NOT INITIAL.
      r = fail( |ERROR: { lv_error }| ).
      RETURN.
    ENDIF.
    READ TABLE lt_rows INTO DATA(ls_row) WITH KEY category = CONV #( i_category ).
    IF sy-subrc = 0.
      r = COND #( WHEN ls_row-failed = abap_true THEN fail( ls_row-result ) ELSE ls_row-result ).
      RETURN.
    ENDIF.
    " the step of the finding was skipped: the user lacks authorizations of SAP's APIs
    DATA(lv_step) = |Step { SWITCH string( i_category WHEN 'ROLE_UPDATE' OR 'BCAT_UPDATE' THEN `Basis`
                                                      WHEN 'USER_ASSIGN' THEN `My user`
                                                      ELSE `Developer` ) } |.
    LOOP AT lt_rows INTO ls_row WHERE category = 'NO_AUTH'.
      IF ls_row-info CS lv_step.
        r = fail( |ERROR: { ls_row-info }| ).
        RETURN.
      ENDIF.
    ENDLOOP.
    r = `Exists already (nothing to do)`.
  ENDMETHOD.


  METHOD kit_url.
    r = COND #( WHEN p_kiturl IS NOT INITIAL THEN p_kiturl ELSE c_kit_repo ).
  ENDMETHOD.


  METHOD kit_state.
    " empty = this report equals installer/zaik_install_and_repair.abap on GitHub (or the source is not
    " readable: MV_KIT_ERROR); `differs` = another version is on GitHub
    DATA lt_local TYPE tt_d_line.
    IF mv_kit_read = abap_false.
      mv_kit_read = abap_true.
      DATA(lv_url) = COND string( WHEN p_kitsrc IS NOT INITIAL THEN p_kitsrc ELSE c_kit_url ).
      GET TIME STAMP FIELD DATA(lv_now).
      lcl_descriptor=>fetch( EXPORTING i_url   = |{ lv_url }{ COND string( WHEN lv_url CS '?' THEN `&` ELSE `?` ) }t={ lv_now }|
                             IMPORTING e_json  = DATA(lv_source)
                                       e_error = mv_kit_error ).
      IF mv_kit_error IS NOT INITIAL.
        " no HTTPS to raw.githubusercontent.com (SSL): the same file via abapGit; repository and branch
        " from the raw URL https://raw.githubusercontent.com/<owner>/<repository>/<branch>/installer/<file>
        SPLIT lv_url AT `/` INTO TABLE DATA(lt_part).
        DATA(lv_git_repo)   = c_kit_repo.
        DATA(lv_git_branch) = `main`.
        DATA(lv_git_file)   = `zaik_install_and_repair.abap`.
        IF lines( lt_part ) = 8 AND lt_part[ 3 ] = `raw.githubusercontent.com`.
          lv_git_repo   = |https://github.com/{ lt_part[ 4 ] }/{ lt_part[ 5 ] }|.
          lv_git_branch = lt_part[ 6 ].
          lv_git_file   = lt_part[ 8 ].
        ENDIF.
        lcl_descriptor=>fetch_abapgit( EXPORTING i_repo   = lv_git_repo
                                                 i_branch = lv_git_branch
                                                 i_file   = lv_git_file
                                       IMPORTING e_json   = lv_source
                                                 e_error  = DATA(lv_git_error) ).
        IF lv_git_error IS INITIAL.
          CLEAR mv_kit_error.
        ELSE.
          mv_kit_error = |{ mv_kit_error } / via abapGit: { lv_git_error }|.
        ENDIF.
      ENDIF.
      REPLACE ALL OCCURRENCES OF cl_abap_char_utilities=>cr_lf IN lv_source WITH cl_abap_char_utilities=>newline.
      SPLIT lv_source AT cl_abap_char_utilities=>newline INTO TABLE DATA(lt_split).
      mt_kit_src = VALUE #( FOR lv_line IN lt_split ( CONV ty_d_line( lv_line ) ) ).
      WHILE mt_kit_src IS NOT INITIAL AND mt_kit_src[ lines( mt_kit_src ) ] IS INITIAL.
        DELETE mt_kit_src INDEX lines( mt_kit_src ).
      ENDWHILE.
      IF mv_kit_error IS INITIAL AND mt_kit_src IS INITIAL.
        mv_kit_error = `empty file`.
      ENDIF.
    ENDIF.
    CHECK mv_kit_error IS INITIAL.
    DATA(lv_prog) = CONV progname( c_kit ).
    READ REPORT lv_prog INTO lt_local.
    WHILE lt_local IS NOT INITIAL AND lt_local[ lines( lt_local ) ] IS INITIAL.
      DELETE lt_local INDEX lines( lt_local ).
    ENDWHILE.
    IF lt_local <> mt_kit_src.
      r = `differs`.
    ENDIF.
  ENDMETHOD.


  METHOD replace_kit.
    " the version on GitHub over this report: syntax check first, INSERT REPORT (the report keeps its
    " package and attributes). The running code stays the old one - the run stops (MV_KIT_REPLACED)
    DATA lv_message TYPE string.
    DATA lv_line    TYPE i.
    DATA lv_word    TYPE string.
    IF mt_kit_src IS INITIAL.
      r = fail( |ERROR: version on GitHub not read{ COND string( WHEN mv_kit_error IS NOT INITIAL THEN |: { mv_kit_error }| ) }| ).
      RETURN.
    ENDIF.
    DATA(lv_prog) = CONV progname( c_kit ).
    SYNTAX-CHECK FOR mt_kit_src MESSAGE lv_message LINE lv_line WORD lv_word PROGRAM lv_prog.
    IF sy-subrc <> 0.
      r = fail( |ERROR: version on GitHub has a syntax error in line { lv_line }: { lv_message } - not written| ).
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Write the version on GitHub ({ lines( mt_kit_src ) } lines, syntax OK) over { c_kit }, then stop|.
      RETURN.
    ENDIF.
    INSERT REPORT lv_prog FROM mt_kit_src.
    IF sy-subrc <> 0.
      r = fail( |ERROR: INSERT REPORT { c_kit } rc { sy-subrc }| ).
      RETURN.
    ENDIF.
    COMMIT WORK.
    mv_kit_replaced = abap_true.
    r = |Replaced by the version on GitHub ({ lines( mt_kit_src ) } lines) - start { c_kit } again|.
  ENDMETHOD.


  METHOD kit_package_state.
    " what the kit's own package needs: empty = registered and equal to GitHub
    IF package_exists( p_kitpkg ) = abap_false.
      r = |package { p_kitpkg } missing|.
      RETURN.
    ENDIF.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    IF repo_registered( p_kitpkg ) = abap_false.
      r = |{ p_kitpkg } not registered in abapGit|.
      RETURN.
    ENDIF.
    DATA(lv_count) = 0.
    DATA(lv_i18n)  = 0.
    DATA(lv_error) = ``.
    DATA(lv_empty) = ``.
    PERFORM repo_changes IN PROGRAM (lv_pool) USING p_kitpkg lv_empty lv_empty
                                              CHANGING lv_count lv_i18n lv_error.
    IF lv_error IS NOT INITIAL.
      r = fail( |ERROR: { lv_error }| ).
    ELSEIF lv_count > 0.
      r = |{ lv_count } object(s) differ from GitHub|.
    ENDIF.
  ENDMETHOD.


  METHOD find_kit.
    " KIT_OUTDATED: this report must be the version on GitHub. The step replaces the source (after a
    " syntax check); the code of this run stays the old one, so the run stops and is started again
    IF mv_kit_replaced = abap_true.
      add( i_prio = 0 i_kind = c_install i_category = 'KIT_OUTDATED' i_object = 'PROG' i_name = CONV #( c_kit )
           i_info = |{ c_kit } was replaced by the version on GitHub in this run: start it again| ).
      RETURN.
    ENDIF.
    IF p_kitchk = abap_true.
      DATA(lv_state) = kit_state( ).
      IF lv_state IS NOT INITIAL.
        add( i_prio = 0 i_kind = c_install i_category = 'KIT_OUTDATED' i_object = 'PROG' i_name = CONV #( c_kit )
             i_info = |{ c_kit } differs from { COND string( WHEN p_kitsrc IS NOT INITIAL THEN p_kitsrc ELSE c_kit_url ) }: | &&
                      |the step writes that version over this report, then start it again|
             i_action = 'Replace with the GitHub version' ).
        RETURN.
      ELSEIF mv_kit_error IS NOT INITIAL.
        add( i_kind = c_install i_category = 'KIT_CHECK' i_object = 'PROG' i_name = CONV #( c_kit ) i_warn = abap_true
             i_info = |Version on GitHub not readable ({ mv_kit_error }) - not compared| ).
      ENDIF.
    ENDIF.
    " KIT_UPDATE: the kit's tools in the local package P_KITPKG (abapGit repository P_KITURL)
    CHECK p_kitupd = abap_true OR p_kitonl = abap_true.
    CHECK abapgit_installed( ) = abap_true.
    " the former package ZAIK is registered with the same repository: abapGit would pull the tools
    " into it - remove it first (UNINST_AIK)
    IF p_kitpkg <> c_aik_package AND package_exists( c_aik_package ) = abap_true
       AND repo_registered( c_aik_package ) = abap_true.
      add( i_prio = 3 i_kind = c_install i_category = 'KIT_WAITING' i_object = 'DEVC' i_name = CONV #( p_kitpkg )
           i_info = |{ p_kitpkg } waits for UNINST_AIK: package { c_aik_package } is registered in abapGit with the | &&
                    |kit's repository| ).
      RETURN.
    ENDIF.
    CLEAR mv_failed.
    DATA(lv_package) = kit_package_state( ).
    DATA(lv_package_failed) = mv_failed.
    CLEAR mv_failed.
    CHECK lv_package IS NOT INITIAL.
    IF lv_package_failed = abap_true.
      add( i_prio = 3 i_kind = c_install i_category = 'KIT_UPDATE' i_object = 'DEVC' i_name = CONV #( p_kitpkg )
           i_warn = abap_true i_info = |Tools of the kit ({ kit_url( ) }): { lv_package }| ).
      RETURN.
    ENDIF.
    add( i_prio = 3 i_kind = c_install i_category = 'KIT_UPDATE' i_object = 'DEVC' i_name = CONV #( p_kitpkg )
         i_info = |Tools of the kit (app deployer, run log; { kit_url( ) }): { lv_package }|
         i_action = 'Create, register, pull' ).
  ENDMETHOD.


  METHOD update_kit_package.
    " local package below $TMP (no request), abapGit online repository (branch main), pull without
    " popups. Objects of the repository found in another local package (e.g. the app deployer in $TMP)
    " are moved by abapGit
    DATA(lv_state) = kit_package_state( ).
    IF lv_state IS INITIAL.
      r = `Up to date`.
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |{ COND string( WHEN package_exists( p_kitpkg ) = abap_false THEN |Create local package { p_kitpkg } below $TMP, | ) }| &&
          |{ COND string( WHEN repo_registered( p_kitpkg ) = abap_false THEN |register { kit_url( ) }, | ) }| &&
          |pull (no request: local objects)|.
      RETURN.
    ENDIF.
    IF package_exists( p_kitpkg ) = abap_false.
      DATA lo_package TYPE REF TO if_package.
      DATA(ls_data) = VALUE scompkdtln( devclass   = p_kitpkg
                                        ctext      = 'ABAP Installation Kit: app deployer, run log'
                                        parentcl   = '$TMP'
                                        dlvunit    = 'LOCAL'
                                        language   = 'E'
                                        masterlang = 'E'
                                        as4user    = sy-uname ).
      cl_package_factory=>create_new_package(
        EXPORTING
          i_reuse_deleted_object = abap_true
          i_suppress_dialog      = abap_true
        IMPORTING
          e_package              = lo_package
        CHANGING
          c_package_data         = ls_data
        EXCEPTIONS
          OTHERS                 = 1 ).
      IF sy-subrc <> 0.
        r = fail( |ERROR: package { p_kitpkg } not created: { last_message( ) }| ).
        RETURN.
      ENDIF.
      lo_package->save( EXPORTING i_suppress_dialog = abap_true EXCEPTIONS OTHERS = 1 ).
      IF sy-subrc <> 0.
        r = fail( |ERROR: package { p_kitpkg } not saved: { last_message( ) }| ).
        RETURN.
      ENDIF.
      lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 0 ).
      COMMIT WORK.
      r = |Package { p_kitpkg } created / |.
    ENDIF.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |{ r }ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    DATA(lv_error) = ``.
    DATA(lv_empty) = ``.
    DATA(lv_url)   = kit_url( ).
    IF repo_registered( p_kitpkg ) = abap_false.
      PERFORM repo_register IN PROGRAM (lv_pool) USING p_kitpkg lv_url lv_empty lv_empty CHANGING lv_error.
      IF lv_error IS NOT INITIAL.
        r = fail( |{ r }ERROR: not registered: { lv_error }| ).
        RETURN.
      ENDIF.
      r = |{ r }registered / |.
    ENDIF.
    DATA lt_messages TYPE string_table.
    DATA lv_status   TYPE sy-msgty.
    DATA lv_trkorr   TYPE trkorr.
    PERFORM repo_pull IN PROGRAM (lv_pool) USING p_kitpkg lv_trkorr lv_empty lv_empty
                                           CHANGING lt_messages lv_status lv_error.
    IF lv_error IS NOT INITIAL.
      r = fail( |{ r }ERROR: pull: { lv_error }| ).
      RETURN.
    ENDIF.
    DATA lt_errors TYPE string_table.
    LOOP AT lt_messages INTO DATA(lv_message) WHERE table_line CP 'E *' OR table_line CP 'A *'.
      APPEND lv_message TO lt_errors.
    ENDLOOP.
    DATA(lv_errors) = lines( lt_errors ).
    add_log( i_prio = 3 i_kind = c_install i_category = 'PULL_LOG' i_name = CONV #( p_kitpkg ) it_lines = lt_errors ).
    r = COND #( WHEN lv_errors > 0 THEN fail( |{ r }ERROR: pulled with { lv_errors } error(s), see PULL_LOG| )
                ELSE |{ r }pulled| ).
  ENDMETHOD.


  METHOD find_deployer.
    " the launchpad and SU24 steps need the app deployer - it comes with the kit's package (KIT_UPDATE)
    CHECK NOT line_exists( mt_issues[ category = 'DEPLOYER' ] ).
    DATA(lv_prog) = CONV progname( c_deployer ).
    SELECT SINGLE @abap_true FROM trdir WHERE name = @lv_prog INTO @DATA(lv_exists).
    CHECK lv_exists = abap_false.
    add( i_prio = 2 i_kind = i_kind i_category = 'DEPLOYER' i_object = 'PROG' i_name = CONV #( c_deployer )
         i_warn = abap_true
         i_info = |App deployer { c_deployer } missing: it comes with the kit's package { p_kitpkg } (KIT_UPDATE) - | &&
                  |the launchpad and SU24 steps follow after it| ).
  ENDMETHOD.


  METHOD content_root.
    " package tree of the content: the root package
    r = p_all.
  ENDMETHOD.


  METHOD find_aik_package.
    " package ZAIK of earlier kit versions (contract of the former BAdI deployment descriptors): the
    " deployment data comes from the installation descriptor now. ZAIK goes, but only when nothing
    " outside it uses it any more (BAdI implementations, references to ZIF_AIK_*) - in doubt a hint
    CHECK package_exists( c_aik_package ) = abap_true.
    DATA(lv_name)  = CONV sobj_name( c_aik_package ).
    DATA(lt_users) = aik_users( ).
    IF lt_users IS NOT INITIAL.
      DATA(lt_show) = VALUE string_table( FOR lv_user IN lt_users FROM 1 TO 10 ( lv_user ) ).
      add( i_kind = c_install i_category = 'UNINST_AIK' i_object = 'DEVC' i_name = lv_name
           i_devclass = c_aik_package i_warn = abap_true
           i_info = |Package { c_aik_package } (former BAdI contract of the kit) is still used by | &&
                    |{ lines( lt_users ) } object(s) ({ concat_lines_of( table = lt_show sep = `, ` ) }| &&
                    |{ COND string( WHEN lines( lt_users ) > 10 THEN `, ...` ) }): remove those first, | &&
                    |then the next run deletes { c_aik_package }| ).
      RETURN.
    ENDIF.
    IF abapgit_installed( ) = abap_false.
      add( i_kind = c_install i_category = 'UNINST_AIK' i_object = 'DEVC' i_name = lv_name
           i_devclass = c_aik_package i_warn = abap_true
           i_info = |Package { c_aik_package } of earlier kit versions is no longer needed - deleting it needs | &&
                    |the abapGit developer version| ).
      RETURN.
    ENDIF.
    DATA(lv_registered) = repo_registered( c_aik_package ).
    add( i_kind = c_install i_category = 'UNINST_AIK' i_object = 'DEVC' i_name = lv_name i_devclass = c_aik_package
         i_info = |Package { c_aik_package } of earlier kit versions (contract of the former BAdI deployment | &&
                  |descriptors, { lines( release_content( c_aik_package ) ) } object(s)| &&
                  |{ COND string( WHEN lv_registered = abap_true THEN `, registered in abapGit` ) }) is no longer | &&
                  |needed - nothing outside it uses it, the deployment data comes from the installation descriptor|
         i_action = |Delete package { c_aik_package } (abapGit)| ).
  ENDMETHOD.


  METHOD aik_users.
    " objects outside package ZAIK that still use it: enhancement implementations (ENHO) with BAdI
    " implementations of its enhancement spot (BADIIMPL_ENH) and programs, classes and interfaces
    " that refer to its interfaces ZIF_AIK_* (where-used index WBCROSSGT; the main program of a
    " class or interface include is the name before the '=' padding). Unknown package = a user
    SELECT DISTINCT enhname FROM badiimpl_enh WHERE spotname = @c_aik_spot INTO TABLE @DATA(lt_enho).
    LOOP AT lt_enho INTO DATA(ls_enho).
      DATA(lv_enho) = CONV sobj_name( ls_enho-enhname ).
      SELECT SINGLE devclass FROM tadir
        WHERE pgmid = 'R3TR' AND object = 'ENHO' AND obj_name = @lv_enho
        INTO @DATA(lv_enho_package).
      IF sy-subrc <> 0 OR lv_enho_package <> c_aik_package.
        APPEND |ENHO { lv_enho }| TO rt.
      ENDIF.
      CLEAR lv_enho_package.
    ENDLOOP.

    SELECT DISTINCT include FROM wbcrossgt
      WHERE otype = 'TY' AND name LIKE 'ZIF#_AIK#_%' ESCAPE '#'
      INTO TABLE @DATA(lt_includes).
    LOOP AT lt_includes INTO DATA(ls_include).
      DATA(lv_include) = CONV string( ls_include-include ).
      DATA(lv_main) = CONV sobj_name( segment( val = lv_include index = 1 sep = '=' ) ).
      SELECT SINGLE devclass FROM tadir
        WHERE pgmid = 'R3TR' AND object IN ( 'CLAS', 'INTF', 'PROG' ) AND obj_name = @lv_main
        INTO @DATA(lv_main_package).
      IF sy-subrc <> 0 OR lv_main_package <> c_aik_package.
        APPEND |{ lv_main }| TO rt.
      ENDIF.
      CLEAR lv_main_package.
    ENDLOOP.
    SORT rt.
    DELETE ADJACENT DUPLICATES FROM rt.
  ENDMETHOD.


  METHOD uninstall_aik.
    " the same steps as an uninstall of a repository (UNINST_OBJ, UNINST_PKG, UNINST_REPO): abapGit
    " purge of the objects (abapGit delete passes if ZAIK is not registered), the empty package, then
    " a registration that is left - every deletion recorded in P_TRKORR
    DATA(lv_name) = CONV sobj_name( c_aik_package ).
    " read again right before the deletion: a user may have come since the detection
    DATA(lt_users) = aik_users( ).
    IF lt_users IS NOT INITIAL.
      r = fail( |ERROR: { c_aik_package } is used by { concat_lines_of( table = lt_users sep = `, ` ) } - nothing deleted| ).
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |{ purge_repo( i_name = lv_name i_test = abap_true ) }; then the empty package and the abapGit | &&
          |registration|.
      RETURN.
    ENDIF.
    r = purge_repo( i_name = lv_name i_test = abap_false ).
    IF mv_failed = abap_true OR ( package_exists( c_aik_package ) = abap_true
                         AND release_content( c_aik_package ) IS NOT INITIAL ).
      RETURN.    " objects left: the next round goes on
    ENDIF.
    IF package_exists( c_aik_package ) = abap_true.
      r = |{ r } / { delete_packages( i_name = lv_name i_test = abap_false ) }|.
    ENDIF.
    IF mv_failed = abap_false AND repo_registered( c_aik_package ) = abap_true.
      r = |{ r } / { unregister_repo( i_name = lv_name i_test = abap_false ) }|.
    ENDIF.
  ENDMETHOD.


  METHOD refresh_caches.
    " SAP's own reports, no objects changed, nothing to transport: the gateway model and service
    " alias cache (/IWFND/CACHE_CLEANUP) and the UI5 app index of the apps' BSP applications
    TRY.
        SUBMIT /iwfnd/r_med_cache_cleanup WITH allmodel = abap_true WITH allproxy = abap_true
          EXPORTING LIST TO MEMORY AND RETURN.
        CALL FUNCTION 'LIST_FREE_MEMORY'.
        r = `Gateway cache cleared (/IWFND/R_MED_CACHE_CLEANUP)`.
      CATCH cx_root INTO DATA(lx_gw).
        r = fail( |ERROR gateway cache: { exception_text( lx_gw ) }| ).
    ENDTRY.
    DATA(lv_apps) = 0.
    LOOP AT content( )-apps INTO DATA(ls_app) WHERE bsp IS NOT INITIAL.
      DATA(lv_bsp) = to_upper( ls_app-bsp ).
      SELECT SINGLE @abap_true FROM o2appl WHERE applname = @lv_bsp INTO @DATA(lv_bsp_exists).
      CHECK sy-subrc = 0.
      TRY.
          SUBMIT /ui5/app_index_calculate WITH p_repo = lv_bsp EXPORTING LIST TO MEMORY AND RETURN.
          CALL FUNCTION 'LIST_FREE_MEMORY'.
          lv_apps += 1.
        CATCH cx_root INTO DATA(lx_idx).
          r = fail( |{ r } / ERROR app index { lv_bsp }: { exception_text( lx_idx ) }| ).
      ENDTRY.
      CLEAR lv_bsp_exists.
    ENDLOOP.
    r = |{ r } / UI5 app index of { lv_apps } app(s) recalculated (/UI5/APP_INDEX_CALCULATE)|.
  ENDMETHOD.


  METHOD catalog_references.
    " other catalog pages (business catalogs of the role administration) that reference tiles or
    " target mappings of the technical catalog I_CATALOG, as "name (count), ..."; with I_BROKEN only
    " references whose target is gone (a new installation creates the apps with new IDs). Read-only,
    " SAP's page builder tables (configuration and customizing layer)
    TYPES: BEGIN OF ty_ref,
             parentid        TYPE /ui2/pb_c_chip-parentid,
             referencechipid TYPE /ui2/pb_c_chip-referencechipid,
           END OF ty_ref.
    DATA lt_refs TYPE STANDARD TABLE OF ty_ref WITH EMPTY KEY.
    DATA(lv_page)   = |X-SAP-UI2-CATALOGPAGE:{ i_catalog }|.
    DATA(lv_prefix) = replace( val = |X-SAP-UI2-PAGE:{ lv_page }:| sub = `_` with = `#_` occ = 0 ) && `%`.
    SELECT parentid, referencechipid FROM /ui2/pb_c_chip
      WHERE referencechipid LIKE @lv_prefix ESCAPE '#' AND parentid <> @lv_page
      INTO CORRESPONDING FIELDS OF TABLE @lt_refs.
    SELECT parentid, referencechipid FROM /ui2/pb_c_chipm
      WHERE referencechipid LIKE @lv_prefix ESCAPE '#' AND parentid <> @lv_page
      APPENDING CORRESPONDING FIELDS OF TABLE @lt_refs.
    SORT lt_refs BY parentid referencechipid.
    DELETE ADJACENT DUPLICATES FROM lt_refs COMPARING parentid referencechipid.

    DATA lv_last  TYPE string.
    DATA lv_count TYPE i.
    LOOP AT lt_refs INTO DATA(ls_ref).
      IF i_broken = abap_true.
        SELECT SINGLE @abap_true FROM /ui2/pb_c_chip
          WHERE id = @ls_ref-referencechipid AND parentid = @lv_page
          INTO @DATA(lv_found).
        IF sy-subrc = 0.
          CLEAR lv_found.
          CONTINUE.
        ENDIF.
      ENDIF.
      DATA(lv_name) = replace( val = CONV string( ls_ref-parentid ) sub = `X-SAP-UI2-CATALOGPAGE:` with = `` ).
      IF lv_name <> lv_last AND lv_last IS NOT INITIAL.
        r = |{ r }{ COND string( WHEN r IS NOT INITIAL THEN `, ` ) }{ lv_last } ({ lv_count })|.
        CLEAR lv_count.
      ENDIF.
      lv_last  = lv_name.
      lv_count = lv_count + 1.
    ENDLOOP.
    IF lv_last IS NOT INITIAL.
      r = |{ r }{ COND string( WHEN r IS NOT INITIAL THEN `, ` ) }{ lv_last } ({ lv_count })|.
    ENDIF.
  ENDMETHOD.


  METHOD exception_text.
    " text of the exception plus its detail messages (the launchpad API puts the CTS messages
    " into MT_ADDITIONAL_MESSAGES)
    r = ix->get_text( ).
    FIELD-SYMBOLS <lt_messages> TYPE ANY TABLE.
    ASSIGN ix->('MT_ADDITIONAL_MESSAGES') TO <lt_messages>.
    IF sy-subrc = 0.
      LOOP AT <lt_messages> ASSIGNING FIELD-SYMBOL(<ls_message>).
        ASSIGN COMPONENT 'PLAINTEXT' OF STRUCTURE <ls_message> TO FIELD-SYMBOL(<lv_text>).
        IF sy-subrc = 0 AND <lv_text> IS NOT INITIAL.
          r = |{ r } / { <lv_text> }|.
        ENDIF.
      ENDLOOP.
    ENDIF.
  ENDMETHOD.


  METHOD find_to_worklist.
    DATA(lt_types) = VALUE string_table( ( `DDLS` ) ( `DCLS` ) ( `DDLX` ) ( `BDEF` ) ( `SRVD` ) ( `SRVB` ) ).
    LOOP AT lt_types INTO DATA(lv_type).
      LOOP AT select_tadir( CONV #( lv_type ) ) INTO DATA(ls_row).
        add( i_kind = c_tool i_category = 'TO_WORKLIST' i_object = ls_row-object i_name = ls_row-obj_name
             i_devclass = ls_row-devclass
             i_info = `For the mass activation (ADT: Activate Inactive Objects)`
             i_action = 'To worklist' ).
      ENDLOOP.
    ENDLOOP.
  ENDMETHOD.


  METHOD has_blocking.
    " prio 0 always blocks; prio 1 and 2 block while a repair is open
    LOOP AT mt_issues TRANSPORTING NO FIELDS
         WHERE prio = 0 OR ( prio BETWEEN 1 AND 2 AND action IS NOT INITIAL AND status <> c_done ).
      r = abap_true.
      RETURN.
    ENDLOOP.
  ENDMETHOD.


  METHOD check_root.
    SELECT SINGLE package_kind FROM tdevc WHERE devclass = @p_all INTO @DATA(lv_kind).
    DATA(lv_root_exists) = xsdbool( sy-subrc = 0 ).
    IF lv_root_exists = abap_false.
      add( i_prio = 0 i_kind = c_struct i_category = 'ROOT_MISSING' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |Root package { p_all } does not exist: create it (ABAP for Cloud Development), then run the report again| ).
    ELSEIF lv_kind <> '5'.
      add( i_prio = 0 i_kind = c_struct i_category = 'ROOT_LANG' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |Root package { p_all } is not ABAP for Cloud Development ('{ lv_kind }'): new subpackages | &&
                    |inherit it - create it again as ABAP for Cloud Development while it is empty| ).
    ENDIF.
    " a real run records every change: without a request the package API and abapGit fail later with
    " misleading messages ("already exists in the buffer") and abapGit creates missing packages itself
    " (without parent, component HOME). Any recording package of the tree counts - new packages
    " inherit the recording of the root
    IF p_test = abap_false AND p_trkorr IS INITIAL AND lv_root_exists = abap_true.
      DATA lr_tree TYPE RANGE OF devclass.
      lr_tree = VALUE #( FOR lv_pack IN root_tree( ) ( sign = 'I' option = 'EQ' low = lv_pack ) ).
      SELECT devclass FROM tdevc WHERE devclass IN @lr_tree AND korrflag = @abap_true
        INTO TABLE @DATA(lt_recording) UP TO 3 ROWS.
      IF lt_recording IS NOT INITIAL.
        add( i_prio = 0 i_kind = c_struct i_category = 'NO_REQUEST' i_object = 'DEVC' i_name = CONV #( p_all )
             i_info = |Package { lt_recording[ 1 ]-devclass } records changes: enter a workbench request in P_TRKORR | &&
                      |(field "Record changes in request") or start a test run| ).
      ENDIF.
    ENDIF.
    find_fac_missing( ).
  ENDMETHOD.


  METHOD find_fac_missing.
    " Fiori and authorization content in a repository tree needs a package outside the repositories
    " (FIORI_AUTH moves it there). Without one in the descriptor abapGit tries to delete the content
    " on the next pull, the deletion fails and the whole pull stops - stop before
    CHECK p_fac IS INITIAL OR p_facnac IS INITIAL.
    DATA lr_repo_tree TYPE RANGE OF devclass.
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo) WHERE package IS NOT INITIAL.
      lr_repo_tree = VALUE #( BASE lr_repo_tree FOR lv_sub IN subtree( CONV #( ls_repo-package ) )
                              ( sign = 'I' option = 'EQ' low = lv_sub ) ).
    ENDLOOP.
    CHECK lr_repo_tree IS NOT INITIAL.
    " UIAD: a project may deliver launchpad apps by abapGit (as FIND_FIORI_AUTH)
    SELECT object, obj_name, devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object IN ('G4BA','SUSH','UIAC','NONT','RONT')
        AND devclass IN @lr_repo_tree AND delflag = @space
      INTO TABLE @DATA(lt_objects).
    DATA(lv_count) = 0.
    DATA(lv_list)  = ``.
    LOOP AT lt_objects INTO DATA(ls_object).
      CHECK fac_target( ls_object-devclass ) IS INITIAL.
      lv_count += 1.
      IF lv_count <= 5.
        lv_list = |{ lv_list } { ls_object-object } { ls_object-obj_name }|.
      ENDIF.
    ENDLOOP.
    IF lv_count > 0.
      add( i_prio = 0 i_kind = c_struct i_category = 'FAC_MISSING' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |{ lv_count } Fiori and authorization object(s) in repository packages:{ lv_list }| &&
                    |{ COND string( WHEN lv_count > 5 THEN ` ...` ) } - the installation descriptor names no | &&
                    |package for them (fioriAuthContent.{ COND string( WHEN p_fac IS INITIAL THEN `abapCloud`
                                                                       ELSE `standardAbap` ) } missing): | &&
                    |the next pull would try to delete them and stop| ).
      RETURN.
    ENDIF.
    " nothing there yet, but publishing a service binding of the repositories creates it
    CHECK p_fac IS INITIAL AND p_facnac IS INITIAL.
    SELECT SINGLE obj_name FROM tadir
      WHERE pgmid = 'R3TR' AND object = 'SRVB' AND devclass IN @lr_repo_tree AND delflag = @space
      INTO @DATA(lv_srvb).
    IF sy-subrc = 0.
      add( i_prio = 1 i_kind = c_struct i_category = 'FAC_MISSING' i_object = 'SRVB' i_name = lv_srvb
           i_warn = abap_true
           i_info = |The repositories contain service bindings (e.g. { lv_srvb }), the installation descriptor | &&
                    |names no package for Fiori and authorization content (fioriAuthContent): publishing creates | &&
                    |service groups and SU22 values in the repository packages, the next pull stops on them| ).
    ELSE.
      " first installation: no object in the system yet, but the descriptor names service bindings
      LOOP AT lcl_descriptor=>gs-apps INTO DATA(ls_app) WHERE service_binding IS NOT INITIAL.
        add( i_prio = 1 i_kind = c_struct i_category = 'FAC_MISSING' i_object = 'SRVB'
             i_name = CONV #( ls_app-service_binding ) i_warn = abap_true
             i_info = |The installation descriptor names service bindings (apps, e.g. { ls_app-service_binding }) | &&
                      |but no package for Fiori and authorization content (fioriAuthContent): publishing creates | &&
                      |service groups and SU22 values in the repository packages, the next pull stops on them| ).
        EXIT.
      ENDLOOP.
    ENDIF.
    IF repo_selected( ) = abap_true AND abapgit_installed( ) = abap_false.
      add( i_prio = 0 i_kind = c_install i_category = 'ABAPGIT_ABSENT' i_object = 'CLAS'
           i_name = 'ZCL_ABAPGIT_REPO_SRV'
           i_info = `abapGit developer version missing - the standalone version is not enough (its classes are local ` &&
                    `to its program). In the standalone version: "New Online" https://github.com/abapGit/abapGit into ` &&
                    `a local package (e.g. $ABAPGIT), pull, then run the kit again` ).
    ENDIF.
  ENDMETHOD.


  METHOD root_tree.
    " the root package and all its subpackages; leftovers waiting for deletion (*TO_BE_DELETED*,
    " whole subtree) are not part of the installation
    rt = subtree( p_all ).
  ENDMETHOD.


  METHOD subtree.
    rt = VALUE #( ( i_root ) ).
    DATA(lv_index) = 1.
    WHILE lv_index <= lines( rt ).
      DATA(lv_parent) = rt[ lv_index ].
      SELECT devclass FROM tdevc WHERE parentcl = @lv_parent INTO TABLE @DATA(lt_sub).
      DELETE lt_sub WHERE table_line CP '*TO_BE_DELETED*'.
      APPEND LINES OF lt_sub TO rt.
      lv_index += 1.
    ENDWHILE.
  ENDMETHOD.


  METHOD system_release.
    SELECT SINGLE release FROM cvers WHERE component = 'SAP_BASIS' INTO @DATA(lv_release).
    r = COND #( WHEN lv_release CO '0123456789 ' AND lv_release IS NOT INITIAL THEN CONV i( lv_release ) ).
  ENDMETHOD.


  METHOD required_release.
    " package name suffix _YYYY = needs the on-premise release of that year (SAP_BASIS);
    " no suffix: 0 = any release
    DATA(lv_name) = condense( CONV string( i_devclass ) ).
    DATA(lv_len) = strlen( lv_name ).
    CHECK lv_len > 5.
    DATA(lv_year) = substring( val = lv_name off = lv_len - 4 len = 4 ).
    CHECK substring( val = lv_name off = lv_len - 5 len = 1 ) = '_' AND lv_year CO '0123456789'.
    r = SWITCH #( lv_year WHEN '2020' THEN 755 WHEN '2021' THEN 756 WHEN '2022' THEN 757
                          WHEN '2023' THEN 758 WHEN '2025' THEN 816
                          ELSE COND #( WHEN lv_year > '2025' THEN 817 ) ).
  ENDMETHOD.


  METHOD release_packages.
    " packages below i_root that need a newer release than this system (top of each subtree only,
    " the folder exclusion covers the subpackages)
    DATA lv_parent TYPE devclass.
    DATA(lv_system) = system_release( ).
    CHECK lv_system > 0.
    DATA(lt_tree) = subtree( i_root ).
    LOOP AT lt_tree INTO DATA(lv_pack).
      CHECK required_release( lv_pack ) > lv_system.
      CLEAR lv_parent.
      SELECT SINGLE parentcl FROM tdevc WHERE devclass = @lv_pack INTO @lv_parent.
      CHECK required_release( lv_parent ) <= lv_system.
      APPEND CONV string( lv_pack ) TO rt.
    ENDLOOP.
  ENDMETHOD.


  METHOD release_tree.
    " all packages (with subpackages) below the root that need a newer release
    LOOP AT release_packages( p_all ) INTO DATA(lv_pack).
      APPEND LINES OF subtree( CONV #( lv_pack ) ) TO rt.
    ENDLOOP.
  ENDMETHOD.


  METHOD transport_mix.
    " abapGit records one pull in one request; CTS asks with a popup (dump in background) when a
    " package's route does not fit that request. Packages without recording do not count.
    DATA lt_routes TYPE string_table.
    DATA(lt_tree) = subtree( i_root ).
    DATA(lt_skip) = release_tree( ).
    LOOP AT lt_tree INTO DATA(lv_pack).
      CHECK NOT line_exists( lt_skip[ table_line = lv_pack ] ).
      SELECT SINGLE korrflag, pdevclass FROM tdevc WHERE devclass = @lv_pack INTO @DATA(ls_pack).
      CHECK sy-subrc = 0 AND ls_pack-korrflag IS NOT INITIAL.
      DATA(lv_route) = COND string( WHEN ls_pack-pdevclass IS INITIAL THEN `local` ELSE CONV string( ls_pack-pdevclass ) ).
      IF NOT line_exists( lt_routes[ table_line = lv_route ] ).
        APPEND lv_route TO lt_routes.
      ENDIF.
    ENDLOOP.
    CHECK lt_routes IS NOT INITIAL.
    IF lines( lt_routes ) > 1.
      r = |packages record into different routes ({ concat_lines_of( table = lt_routes sep = `, ` ) })|.
      RETURN.
    ENDIF.
    CHECK p_trkorr IS NOT INITIAL.
    SELECT SINGLE strkorr, tarsystem FROM e070 WHERE trkorr = @p_trkorr INTO @DATA(ls_request).
    IF sy-subrc <> 0.
      r = |request { p_trkorr } does not exist|.
      RETURN.
    ENDIF.
    IF ls_request-strkorr IS NOT INITIAL.
      SELECT SINGLE tarsystem FROM e070 WHERE trkorr = @ls_request-strkorr INTO @ls_request-tarsystem.
    ENDIF.
    IF lt_routes[ 1 ] = `local` AND ls_request-tarsystem IS NOT INITIAL.
      r = |packages are local, request { p_trkorr } has target { ls_request-tarsystem }: use a local request|.
    ELSEIF lt_routes[ 1 ] <> `local` AND ls_request-tarsystem IS INITIAL.
      r = |packages have transport layer { lt_routes[ 1 ] }, request { p_trkorr } is local: use a request with that target|.
    ENDIF.
  ENDMETHOD.


  METHOD expected_packages.
    " package structure below the root from the installation descriptor (parent ROOT = P_ALL);
    " translations of the descriptions come with the repositories or the translation tool - the
    " kit writes no texts directly. Derived first (parents before children): the package of every
    " repository (abapGit needs it to register the repository) and the packages for Fiori and authorization content
    " (in no repository) - the descriptor lists them only to give another parent or text. Its
    " "packages" then only need what abapGit cannot create right: a package with another ABAP
    " language version than its parent (abapGit takes the parent's), e.g. Standard ABAP below ABAP Cloud
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo) WHERE package IS NOT INITIAL.
      CHECK NOT line_exists( lcl_descriptor=>gs-packages[ name = ls_repo-package ] ).
      APPEND VALUE #( devclass = ls_repo-package parentcl = p_all
                      text_en  = |{ ls_repo-name } ({ p_all })| ) TO rt.
    ENDLOOP.
    IF p_fac IS NOT INITIAL AND NOT line_exists( lcl_descriptor=>gs-packages[ name = CONV string( p_fac ) ] ).
      APPEND VALUE #( devclass = p_fac parentcl = p_all
                      text_en  = 'Fiori and authorization content (not in a repository)' ) TO rt.
    ENDIF.
    IF p_facnac IS NOT INITIAL AND p_facnac <> p_fac
       AND NOT line_exists( lcl_descriptor=>gs-packages[ name = CONV string( p_facnac ) ] ).
      APPEND VALUE #( devclass = p_facnac parentcl = COND #( WHEN p_fac IS NOT INITIAL THEN p_fac ELSE p_all )
                      text_en  = 'Fiori and authorization content - Standard ABAP' ) TO rt.
    ENDIF.
    LOOP AT lcl_descriptor=>gs-packages INTO DATA(ls_package) WHERE name IS NOT INITIAL AND parent IS NOT INITIAL.
      APPEND VALUE #( devclass = ls_package-name
                      parentcl = COND #( WHEN ls_package-parent = `ROOT` THEN p_all ELSE CONV devclass( ls_package-parent ) )
                      text_en  = condense( ls_package-description ) ) TO rt.
    ENDLOOP.
  ENDMETHOD.


  METHOD package_exists.
    SELECT SINGLE @abap_true FROM tdevc WHERE devclass = @i_devclass INTO @r.
  ENDMETHOD.


  METHOD language_of.
    " explicit in the installation descriptor: the package itself or the nearest parent listed there
    " (templates and packages for Fiori and authorization content by their kind); the root and everything without
    " such a parent: ABAP for Cloud Development
    DATA lv_parent TYPE devclass.
    r = '5'.
    DATA(lv_pack) = i_devclass.
    DO 30 TIMES.
      IF lv_pack = p_tplnac OR lv_pack = p_facnac.
        r = space.
        RETURN.
      ELSEIF lv_pack = p_tplac OR lv_pack = p_fac OR lv_pack = p_all.
        RETURN.
      ENDIF.
      READ TABLE lcl_descriptor=>gs-packages INTO DATA(ls_package) WITH KEY name = CONV string( lv_pack ).
      IF sy-subrc = 0.
        r = lcl_descriptor=>package_kind( ls_package-language_version ).
        RETURN.
      ENDIF.
      CLEAR lv_parent.
      SELECT SINGLE parentcl FROM tdevc WHERE devclass = @lv_pack INTO @lv_parent.
      IF lv_parent IS INITIAL.
        RETURN.
      ENDIF.
      lv_pack = lv_parent.
    ENDDO.
  ENDMETHOD.


  METHOD is_standard.
    r = xsdbool( language_of( i_devclass ) = space ).
  ENDMETHOD.


  METHOD tree_recording.
    " as the root package: a local root (no recording, e.g. 2025) cannot be switched to recording
    " ("No change recording for local packages"), so the whole tree follows the root
    SELECT SINGLE korrflag FROM tdevc WHERE devclass = @p_all INTO @r.
  ENDMETHOD.


  METHOD target_attributes.
    " language version from the installation descriptor; software component and transport layer from
    " the template of the same language version (they differ per system)
    CLEAR: e_source, es_attr.
    DATA(lv_nac) = is_standard( i_devclass ).
    DATA(lv_template) = COND devclass( WHEN lv_nac = abap_true THEN p_tplnac ELSE p_tplac ).
    IF lv_template IS NOT INITIAL AND lv_template <> i_devclass AND package_exists( lv_template ) = abap_true.
      SELECT SINGLE dlvunit, pdevclass FROM tdevc WHERE devclass = @lv_template
        INTO CORRESPONDING FIELDS OF @es_attr.
      e_source = |rule, template { lv_template }|.
    ELSE.
      " no template (or the template itself): component and transport layer of the root package -
      " a package of the tree in another component (e.g. HOME, as abapGit creates a missing package)
      " cannot use the project's ABAP Cloud objects ("use of ... not permitted"); a package that moves
      " to a new parent (I_LIKE) takes them from that one; the root package keeps its own
      DATA(lv_like) = COND devclass( WHEN i_like IS NOT INITIAL THEN i_like
                                     WHEN i_devclass <> p_all AND package_exists( p_all ) = abap_true THEN p_all
                                     ELSE i_devclass ).
      SELECT SINGLE dlvunit, pdevclass FROM tdevc WHERE devclass = @lv_like
        INTO CORRESPONDING FIELDS OF @es_attr.
      e_source = COND #( WHEN i_like IS NOT INITIAL THEN |rule, parent { i_like }|
                         WHEN lv_like = p_all    THEN |rule, root { p_all }|
                         ELSE `rule` ).
      IF sy-subrc <> 0.
        SELECT SINGLE dlvunit, pdevclass FROM tdevc WHERE devclass = @p_all
          INTO CORRESPONDING FIELDS OF @es_attr.
        e_source = |rule, root { p_all }|.
      ENDIF.
    ENDIF.
    es_attr-package_kind = COND #( WHEN lv_nac = abap_true THEN space ELSE '5' ).

    " Standard ABAP needs a software component that allows it: on some systems the local component
    " (e.g. ZLOCAL on 2023) allows ABAP for Cloud Development only (ABAP_LANGU_SWCMP) - then HOME.
    " Read dynamically: the table does not exist on every release
    IF lv_nac = abap_true AND es_attr-dlvunit IS NOT INITIAL.
      DATA lv_allowed TYPE string.
      DATA(lv_where) = |DLVUNIT = '{ es_attr-dlvunit }'|.
      TRY.
          SELECT SINGLE ('ALLOWED_ABAP_LANGUAGE_VERSIONS') FROM ('ABAP_LANGU_SWCMP') WHERE (lv_where)
            INTO @lv_allowed.
          IF sy-subrc = 0 AND condense( lv_allowed ) = '5'.
            e_source = |{ e_source }; component { es_attr-dlvunit } allows ABAP Cloud only -> HOME|.
            es_attr-dlvunit = 'HOME'.
          ENDIF.
        CATCH cx_sy_dynamic_osql_error.
          CLEAR lv_allowed.
      ENDTRY.
    ENDIF.
  ENDMETHOD.


  METHOD find_missing_packages.
    LOOP AT expected_packages( ) INTO DATA(ls_exp).
      " exists, but not where the descriptor wants it - e.g. a repository package that abapGit
      " created itself (no parent, component HOME) when the kit could not create it first
      SELECT SINGLE parentcl FROM tdevc WHERE devclass = @ls_exp-devclass INTO @DATA(lv_parent_now).
      IF sy-subrc = 0.
        IF lv_parent_now <> ls_exp-parentcl AND ls_exp-parentcl IS NOT INITIAL.
          add( i_prio = 1 i_kind = c_struct i_category = COND ty_category( WHEN lv_parent_now IS INITIAL THEN 'PKG_PARENT'
                                                                  ELSE 'PKG_REPARENT' )
               i_object = 'DEVC' i_name = CONV #( ls_exp-devclass ) i_devclass = ls_exp-parentcl
               i_info = |Package { ls_exp-devclass } is { COND string( WHEN lv_parent_now IS INITIAL THEN `without parent`
                                                                      ELSE |below { lv_parent_now }| ) }, | &&
                        |the installation descriptor expects it below { ls_exp-parentcl }|
               i_action = |Move below { ls_exp-parentcl } (package API)| ).
        ENDIF.
        CONTINUE.
      ENDIF.
      add( i_prio = 1 i_kind = c_struct i_category = 'PKG_MISSING' i_object = 'DEVC'
           i_name = CONV #( ls_exp-devclass ) i_devclass = ls_exp-parentcl
           i_info = |Package of the descriptor structure missing { COND string( WHEN ls_exp-parentcl IS INITIAL
                                                                                 THEN `(without parent)`
                                                                                 ELSE |below { ls_exp-parentcl }| ) }: | &&
                    |create it before pulling the repositories|
           i_action = |Create ({ COND string( WHEN is_standard( ls_exp-devclass ) = abap_true
                                              THEN `Standard ABAP` ELSE `ABAP Cloud` ) })| ).
    ENDLOOP.
  ENDMETHOD.


  METHOD find_package_attributes.
    IF p_tplac IS NOT INITIAL AND package_exists( p_tplac ) = abap_false.
      add( i_prio = 1 i_kind = c_struct i_category = 'PKG_ATTR' i_object = 'DEVC' i_name = CONV #( p_tplac )
           i_info = |Template { p_tplac } missing: component and transport layer of ABAP Cloud packages are not checked| ).
    ENDIF.
    IF p_tplnac IS NOT INITIAL AND package_exists( p_tplnac ) = abap_false.
      add( i_prio = 1 i_kind = c_struct i_category = 'PKG_ATTR' i_object = 'DEVC' i_name = CONV #( p_tplnac )
           i_info = |Template { p_tplnac } missing: component and transport layer of Standard ABAP packages are not checked| ).
    ENDIF.

    " only packages in the tree below the root: leftovers elsewhere (e.g. Z_TO_BE_DELETED) are not touched
    DATA(lt_tree) = root_tree( ).
    DATA(lv_root_korr) = tree_recording( ).
    " the root package itself (its other attributes are checked with prio 0)
    SELECT SINGLE korrflag FROM tdevc WHERE devclass = @p_all INTO @DATA(lv_root_now).
    IF sy-subrc = 0 AND lv_root_now <> lv_root_korr.
      add( i_prio = 1 i_kind = c_struct i_category = 'PKG_ATTR' i_object = 'DEVC' i_name = CONV #( p_all )
           i_devclass = p_all
           i_info = |Root package: change recording '{ lv_root_now }' -> '{ lv_root_korr }' (Standard ABAP | &&
                    |packages need HOME, HOME records changes)|
           i_action = 'Set attributes (package API)' ).
    ENDIF.
    " only packages the installation asks for: others (e.g. of an earlier name, PKG_OBSOLETE) have no
    " expected language version or attributes
    DATA(lt_known) = known_packages( ).
    LOOP AT lt_tree INTO DATA(lv_pack) FROM 2.   " line 1 = root package: prio 0
      CHECK line_exists( lt_known[ table_line = lv_pack ] ).
      DATA(ls_tadir) = VALUE ty_tadir( object = 'DEVC' obj_name = lv_pack devclass = lv_pack ).
      SELECT SINGLE dlvunit, package_kind, pdevclass, korrflag FROM tdevc WHERE devclass = @lv_pack INTO @DATA(ls_old).
      CHECK sy-subrc = 0.       " no TDEVC: ORPHAN_TADIR
      target_attributes( EXPORTING i_devclass = lv_pack IMPORTING e_source = DATA(lv_source) es_attr = DATA(ls_new) ).
      " short text as in package.devc.xml of the repository: otherwise abapGit deserializes the
      " package on the next pull and resets it (Standard ABAP, HOME, no parent)
      DATA(lt_texts) = repo_texts( ).
      READ TABLE lt_texts INTO DATA(ls_repo_text) WITH TABLE KEY devclass = lv_pack.
      IF sy-subrc = 0.
        SELECT SINGLE masterlang FROM tadir
          WHERE pgmid = 'R3TR' AND object = 'DEVC' AND obj_name = @lv_pack
          INTO @DATA(lv_masterlang).
        SELECT SINGLE ctext FROM tdevct
          WHERE devclass = @lv_pack AND spras = @( COND #( WHEN lv_masterlang IS INITIAL THEN 'E' ELSE lv_masterlang ) )
          INTO @DATA(lv_ctext).
        IF lv_ctext <> ls_repo_text-ctext.
          add( i_prio = 1 i_kind = c_struct i_category = 'PKG_TEXT' i_object = 'DEVC' i_name = ls_tadir-obj_name
               i_devclass = ls_tadir-devclass
               i_info = |Short text '{ lv_ctext }' differs from package.devc.xml '{ ls_repo_text-ctext }': the pull | &&
                        |would reset the package (Standard ABAP, HOME, no parent)|
               i_action = 'Set short text (package API)' ).
        ENDIF.
        CLEAR: lv_masterlang, lv_ctext.
      ENDIF.
      " language version (e.g. reset by a pull: abapGit deserializes package.devc.xml when it differs)
      IF ls_old-package_kind <> ls_new-package_kind.
        add( i_prio = 1 i_kind = c_struct i_category = 'PKG_LANG' i_object = 'DEVC' i_name = ls_tadir-obj_name
             i_devclass = ls_tadir-devclass
             i_info = |Language version '{ ls_old-package_kind }', the installation descriptor expects | &&
                      |'{ ls_new-package_kind }' ({ COND string( WHEN ls_new-package_kind = space THEN `Standard ABAP`
                                                                ELSE `ABAP for Cloud Development` ) })|
             i_action = 'Set language version (package API)' ).
      ENDIF.
      DATA(lv_diff) = ``.
      IF ls_old-dlvunit <> ls_new-dlvunit.
        lv_diff = |{ lv_diff }{ COND string( WHEN lv_diff IS NOT INITIAL THEN `, ` ) }component { ls_old-dlvunit } -> { ls_new-dlvunit }|.
      ENDIF.
      IF ls_old-pdevclass <> ls_new-pdevclass.
        lv_diff = |{ lv_diff }{ COND string( WHEN lv_diff IS NOT INITIAL THEN `, ` ) }transport layer '{ ls_old-pdevclass }' -> '{ ls_new-pdevclass }'|.
      ENDIF.
      " change recording as in the root package: abapGit refuses a repository that mixes recording
      " and local packages ("Mix of transportable and non-transportable packages")
      " only switched on: a package CTS wants recording (HOME, PKG_RECORD) cannot be switched off
      IF lv_root_korr = abap_true AND ls_old-korrflag IS INITIAL.
        lv_diff = |{ lv_diff }{ COND string( WHEN lv_diff IS NOT INITIAL THEN `, ` ) }change recording | &&
                  |'{ ls_old-korrflag }' -> '{ lv_root_korr }' (as root { p_all })|.
      ENDIF.
      CHECK lv_diff IS NOT INITIAL.
      add( i_prio = 1 i_kind = c_struct i_category = 'PKG_ATTR' i_object = 'DEVC' i_name = ls_tadir-obj_name
           i_devclass = ls_tadir-devclass
           i_info = |{ COND string( WHEN ls_new-package_kind = space THEN `Standard ABAP`
                                    ELSE `ABAP for Cloud Development` ) } package ({ lv_source }): { lv_diff }|
           i_action = 'Set attributes (package API)' ).
    ENDLOOP.
  ENDMETHOD.


  METHOD create_package.
    DATA lo_package TYPE REF TO if_package.
    DATA(lv_pack) = CONV devclass( i_name ).
    DATA(lt_expected) = expected_packages( ).
    READ TABLE lt_expected INTO DATA(ls_exp) WITH KEY devclass = lv_pack.
    IF sy-subrc <> 0.
      r = fail( `ERROR: not part of the standard structure` ).
      RETURN.
    ENDIF.
    IF package_exists( lv_pack ) = abap_true.
      r = `Package exists`.
      RETURN.
    ENDIF.

    DATA(lv_prefix) = ``.
    IF ls_exp-parentcl IS NOT INITIAL AND package_exists( ls_exp-parentcl ) = abap_false.
      IF i_test = abap_true.
        r = |Possible after { ls_exp-parentcl } has been created|.
        RETURN.
      ENDIF.
      lv_prefix = |{ create_package( i_name = CONV #( ls_exp-parentcl ) i_test = abap_false ) } / |.
      IF mv_failed = abap_true.
        r = lv_prefix.
        RETURN.
      ENDIF.
    ENDIF.

    IF i_test = abap_true.
      r = |Create { COND string( WHEN ls_exp-parentcl IS INITIAL THEN `without parent`
                                 ELSE |below { ls_exp-parentcl }| ) } as { COND string( WHEN is_standard( lv_pack ) = abap_true
                                                               THEN `Standard ABAP` ELSE `ABAP Cloud` ) }|
       && COND string( WHEN p_trkorr IS NOT INITIAL THEN |, request { p_trkorr }| ).
      RETURN.
    ENDIF.

    " package API with the attributes by rule (language version, component, transport layer);
    " saving with P_TRKORR records R3TR DEVC in the request
    " without parent: recording and transport class like the root package
    DATA(lv_like) = COND devclass( WHEN ls_exp-parentcl IS INITIAL THEN p_all ELSE ls_exp-parentcl ).
    SELECT SINGLE korrflag, tpclass FROM tdevc
      WHERE devclass = @lv_like
      INTO @DATA(ls_parent).
    target_attributes( EXPORTING i_devclass = lv_pack IMPORTING es_attr = DATA(ls_attr) ).
    " short text as in package.devc.xml of the repository (else the pull resets the package, PKG_TEXT),
    " then the descriptor
    DATA(lt_texts) = repo_texts( ).
    READ TABLE lt_texts INTO DATA(ls_repo_text) WITH TABLE KEY devclass = lv_pack.
    DATA(ls_data) = VALUE scompkdtln( devclass   = lv_pack
                                      ctext      = COND #( WHEN ls_repo_text-ctext IS NOT INITIAL THEN ls_repo_text-ctext
                                                           WHEN ls_exp-text_en IS NOT INITIAL
                                                           THEN ls_exp-text_en ELSE CONV #( lv_pack ) )
                                      parentcl   = ls_exp-parentcl
                                      dlvunit    = ls_attr-dlvunit
                                      " like the parent: below a local package CTS refuses change recording
                                      " on creation ("No change recording for local packages"); PKG_ATTR
                                      " switches a HOME package to recording in the next round
                                      korrflag   = ls_parent-korrflag
                                      pdevclass  = ls_attr-pdevclass
                                      tpclass    = ls_parent-tpclass
                                      packkind   = ls_attr-package_kind
                                      language   = 'E'
                                      masterlang = 'E'
                                      as4user    = sy-uname ).
    cl_package_factory=>create_new_package(
      EXPORTING
        i_reuse_deleted_object = abap_true
        i_suppress_dialog      = abap_true
      IMPORTING
        e_package              = lo_package
      CHANGING
        c_package_data         = ls_data
      EXCEPTIONS
        OTHERS                 = 1 ).
    IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
      r = fail( |{ lv_prefix }ERROR create: { last_message( ) }| ).
      RETURN.
    ENDIF.
    " the factory takes the language version of the parent (a Standard ABAP package below an
    " ABAP Cloud parent becomes ABAP Cloud): set it explicitly via its sign, as abapGit does
    ls_data-packkind = ls_attr-package_kind.
    lo_package->set_all_attributes( EXPORTING  i_package_data = ls_data
                                               i_data_sign    = VALUE scompksign( packkind = abap_true )
                                    EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0.
      r = fail( |{ lv_prefix }ERROR language version: { last_message( ) }| ).
      lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
      RETURN.
    ENDIF.
    lo_package->save( EXPORTING  i_transport_request = p_trkorr
                                 i_suppress_dialog   = abap_true
                      EXCEPTIONS OTHERS              = 1 ).
    IF sy-subrc <> 0.
      r = fail( |{ lv_prefix }ERROR save: { last_message( ) }| ).
      lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
      RETURN.
    ENDIF.
    lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
    r = |{ lv_prefix }Created ({ COND string( WHEN ls_attr-package_kind = space THEN `Standard ABAP`
                                              ELSE `ABAP Cloud` ) }, component { ls_attr-dlvunit }), | &&
        |recorded in { COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }|.
  ENDMETHOD.


  METHOD set_package_parent.
    " package API (like SE21/ADT): parent from the installation descriptor, component and transport
    " layer by rule (as PKG_ATTR), change recording as the root; SAVE with P_TRKORR records R3TR DEVC.
    " The language version: PKG_LANG (SET_PACKAGE_LANGUAGE)
    DATA lo_package TYPE REF TO if_package.
    DATA(lv_pack) = CONV devclass( i_name ).
    IF package_exists( i_parent ) = abap_false.
      r = COND #( WHEN i_test = abap_true THEN |Move below { i_parent } (created before in the same run, PKG_MISSING)|
                  ELSE fail( |ERROR: parent { i_parent } does not exist| ) ).
      RETURN.
    ENDIF.
    target_attributes( EXPORTING i_devclass = lv_pack i_like = i_parent
                       IMPORTING e_source = DATA(lv_source) es_attr = DATA(ls_attr) ).
    IF i_test = abap_true.
      r = |Package API: parent { i_parent }, component { ls_attr-dlvunit }, transport layer '{ ls_attr-pdevclass }' | &&
          |({ lv_source }){ COND string( WHEN p_trkorr IS NOT INITIAL THEN |, recorded in { p_trkorr }| ) }|.
      RETURN.
    ENDIF.
    " fresh from the database; a package an earlier step of this run left changed in the buffer of
    " the package API (PAK 141 "already changed in the buffer") is taken from there
    cl_package_factory=>load_package( EXPORTING  i_package_name = lv_pack
                                                 i_force_reload = abap_true
                                      IMPORTING  e_package      = lo_package
                                      EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
      cl_package_factory=>load_package( EXPORTING  i_package_name = lv_pack
                                        IMPORTING  e_package      = lo_package
                                        EXCEPTIONS OTHERS         = 1 ).
    ENDIF.
    IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
      r = fail( |ERROR load: { last_message( ) }| ).
      RETURN.
    ENDIF.
    " an earlier round of this run may still hold the lock ("already locked"): go on, the attribute
    " change below reports the real reason if it fails again
    lo_package->set_changeable( EXPORTING  i_changeable = abap_true i_suppress_dialog = abap_true
                                EXCEPTIONS OTHERS = 1 ).
    DATA(lv_lock_error) = COND string( WHEN sy-subrc <> 0 THEN |lock: { last_message( ) } / | ).
    " only what changes: every signed attribute is checked by CTS again (e.g. component HOME demands
    " change recording, "Change recording must be activated", even when HOME stays HOME)
    SELECT SINGLE dlvunit, pdevclass, korrflag FROM tdevc WHERE devclass = @lv_pack INTO @DATA(ls_now).
    DATA(lv_root_korr) = tree_recording( ).
    DATA(ls_data) = VALUE scompkdtln( devclass  = lv_pack
                                      parentcl  = i_parent
                                      dlvunit   = ls_attr-dlvunit
                                      pdevclass = ls_attr-pdevclass
                                      korrflag  = lv_root_korr ).
    lo_package->set_all_attributes(
      EXPORTING  i_package_data = ls_data
                 i_data_sign    = VALUE scompksign( parentcl  = abap_true
                                                    dlvunit   = xsdbool( ls_now-dlvunit <> ls_attr-dlvunit )
                                                    pdevclass = xsdbool( ls_now-pdevclass <> ls_attr-pdevclass )
                                                    " only switched on
                                                    korrflag  = xsdbool( lv_root_korr = abap_true AND ls_now-korrflag IS INITIAL ) )
      EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0.
      r = fail( |ERROR { lv_lock_error }attributes: { last_message( ) }| ).
    ELSE.
      lo_package->save( EXPORTING  i_transport_request = p_trkorr i_suppress_dialog = abap_true
                        EXCEPTIONS OTHERS              = 1 ).
      r = COND #( WHEN sy-subrc <> 0 THEN fail( |ERROR save: { last_message( ) }| )
                  ELSE |Moved below { i_parent } (component { ls_attr-dlvunit }), recorded in | &&
                       |{ COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }| ).
    ENDIF.
    lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
  ENDMETHOD.


  METHOD find_record_packages.
    " subpackages a pull could not create ("Change recording must be activated for package"): CTS
    " wants them recording (e.g. HOME), abapGit creates them like their parent. The kit creates them
    " with recording in P_TRKORR; the parent comes from the folder structure of the repository
    LOOP AT mt_record_pkgs INTO DATA(lv_entry).
      SPLIT lv_entry AT '|' INTO DATA(lv_pack) DATA(lv_repo).
      CHECK package_exists( CONV #( lv_pack ) ) = abap_false.
      add( i_prio = 1 i_kind = c_struct i_category = 'PKG_RECORD' i_object = 'DEVC' i_name = CONV #( lv_pack )
           i_devclass = CONV #( lv_repo )
           i_info = |Subpackage of { lv_repo }: abapGit cannot create it without change recording| &&
                    COND string( WHEN p_trkorr IS INITIAL THEN ` - enter a request (P_TRKORR)` )
           i_action = COND #( WHEN p_trkorr IS NOT INITIAL THEN 'Create with recording (API)' ) ).
    ENDLOOP.
  ENDMETHOD.


  METHOD create_record_package.
    DATA lo_package TYPE REF TO if_package.
    DATA lv_parent  TYPE devclass.
    DATA(lv_pack) = CONV devclass( i_name ).
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    git_credentials( IMPORTING e_user = DATA(lv_user) e_token = DATA(lv_token) ).
    PERFORM repo_package_parent IN PROGRAM (lv_pool) USING i_repo lv_pack lv_user lv_token CHANGING lv_parent.
    IF lv_parent IS INITIAL OR package_exists( lv_parent ) = abap_false.
      r = fail( |ERROR: parent of { lv_pack } not found in the repository folders ('{ lv_parent }')| ).
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Create below { lv_parent } with change recording, request { p_trkorr }|.
      RETURN.
    ENDIF.
    " component and language version as the parent (the package itself is not there yet)
    target_attributes( EXPORTING i_devclass = lv_parent IMPORTING es_attr = DATA(ls_attr) ).
    " short text as in package.devc.xml: otherwise the next pull resets the package (PKG_TEXT)
    DATA(lt_texts) = repo_texts( ).
    READ TABLE lt_texts INTO DATA(ls_repo_text) WITH TABLE KEY devclass = lv_pack.
    DATA(ls_data) = VALUE scompkdtln( devclass   = lv_pack
                                      ctext      = COND #( WHEN ls_repo_text-ctext IS NOT INITIAL
                                                           THEN ls_repo_text-ctext ELSE CONV #( lv_pack ) )
                                      parentcl   = lv_parent
                                      dlvunit    = ls_attr-dlvunit
                                      korrflag   = abap_true
                                      pdevclass  = ls_attr-pdevclass
                                      packkind   = ls_attr-package_kind
                                      language   = 'E'
                                      masterlang = 'E'
                                      as4user    = sy-uname ).
    cl_package_factory=>create_new_package( EXPORTING  i_reuse_deleted_object = abap_true
                                                       i_suppress_dialog      = abap_true
                                            IMPORTING  e_package              = lo_package
                                            CHANGING   c_package_data         = ls_data
                                            EXCEPTIONS OTHERS                 = 1 ).
    IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
      " the failed pull left the package in the buffer of the package API (same session): take
      " that one and give it change recording
      DATA(lv_create_error) = last_message( ).
      cl_package_factory=>load_package( EXPORTING  i_package_name = lv_pack
                                        IMPORTING  e_package      = lo_package
                                        EXCEPTIONS OTHERS         = 1 ).
      IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
        r = fail( |ERROR create: { lv_create_error }| ).
        RETURN.
      ENDIF.
      lo_package->set_changeable( EXPORTING  i_changeable = abap_true i_suppress_dialog = abap_true
                                  EXCEPTIONS OTHERS = 1 ).
      lo_package->set_all_attributes(
        EXPORTING  i_package_data = ls_data
                   i_data_sign    = VALUE scompksign( korrflag = abap_true dlvunit = abap_true packkind = abap_true )
        EXCEPTIONS OTHERS         = 1 ).
      IF sy-subrc <> 0.
        r = fail( |ERROR create: { lv_create_error } / buffer: { last_message( ) }| ).
        lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
        RETURN.
      ENDIF.
    ENDIF.
    lo_package->save( EXPORTING  i_transport_request = p_trkorr i_suppress_dialog = abap_true
                      EXCEPTIONS OTHERS              = 1 ).
    r = COND #( WHEN sy-subrc <> 0 THEN fail( |ERROR save: { last_message( ) }| )
                ELSE |Created below { lv_parent } with change recording (component { ls_attr-dlvunit }), | &&
                     |recorded in { p_trkorr } - the next pull fills it| ).
    lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
  ENDMETHOD.


  METHOD copy_package_attributes.
    DATA(lv_pack) = CONV devclass( i_name ).
    target_attributes( EXPORTING i_devclass = lv_pack IMPORTING e_source = DATA(lv_source) es_attr = DATA(ls_new) ).
    IF i_test = abap_true.
      r = |Package API: component { ls_new-dlvunit }, | &&
          |transport layer '{ ls_new-pdevclass }' ({ lv_source })| &&
          COND string( WHEN p_trkorr IS NOT INITIAL THEN |, recorded in { p_trkorr }| ).
      RETURN.
    ENDIF.
    r = |{ save_package_attributes( i_devclass = lv_pack is_attr = ls_new ) } ({ lv_source })|.
  ENDMETHOD.


  METHOD repo_texts.
    " the short text of every package in its repository (package.devc.xml). abapGit deserializes a
    " package on pull when that file differs from the system - e.g. only the short text - and then
    " resets it: Standard ABAP, component HOME, no parent. Same text = no reset. Read once per run via
    " the abapGit API; a repository that cannot be read (private, no abapGit) is left out
    IF mv_repo_texts_read = abap_true.
      rt = mt_repo_texts.
      RETURN.
    ENDIF.
    mv_repo_texts_read = abap_true.
    CHECK abapgit_installed( ) = abap_true.
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo) WHERE package IS NOT INITIAL AND url IS NOT INITIAL.
      lcl_descriptor=>fetch_abapgit_files( EXPORTING i_repo   = ls_repo-url
                                           IMPORTING et_files = DATA(lt_files) e_error = DATA(lv_error) ).
      CHECK lv_error IS INITIAL.
      " starting folder and folder logic from .abapgit.xml (defaults of abapGit: /src/, PREFIX)
      DATA(lv_start) = `/src/`.
      DATA(lv_logic) = `PREFIX`.
      READ TABLE lt_files INTO DATA(ls_dot) WITH KEY path = `/` filename = `.abapgit.xml`.
      IF sy-subrc = 0.
        DATA(lv_dot) = cl_abap_codepage=>convert_from( ls_dot-data ).
        FIND PCRE `<STARTING_FOLDER>([^<]*)</STARTING_FOLDER>` IN lv_dot SUBMATCHES DATA(lv_found).
        IF sy-subrc = 0 AND lv_found IS NOT INITIAL.
          lv_start = lv_found.
        ENDIF.
        FIND PCRE `<FOLDER_LOGIC>([^<]*)</FOLDER_LOGIC>` IN lv_dot SUBMATCHES lv_found.
        IF sy-subrc = 0 AND lv_found IS NOT INITIAL.
          lv_logic = to_upper( lv_found ).
        ENDIF.
      ENDIF.
      DATA(lv_start_len) = strlen( lv_start ).
      LOOP AT lt_files INTO DATA(ls_file) WHERE filename = `package.devc.xml`.
        CHECK strlen( ls_file-path ) >= lv_start_len AND ls_file-path(lv_start_len) = lv_start.
        DATA(lv_rest) = substring( val = ls_file-path off = lv_start_len ).
        SPLIT lv_rest AT `/` INTO TABLE DATA(lt_folders).
        DELETE lt_folders WHERE table_line IS INITIAL.
        " folder -> package: PREFIX = parent name + '_' + folder; FULL = the folder is the name
        DATA(lv_package) = CONV string( ls_repo-package ).
        LOOP AT lt_folders INTO DATA(lv_folder).
          lv_package = COND #( WHEN lv_logic = `FULL` THEN to_upper( lv_folder )
                               ELSE |{ lv_package }_{ to_upper( lv_folder ) }| ).
        ENDLOOP.
        DATA(lv_xml) = cl_abap_codepage=>convert_from( ls_file-data ).
        FIND PCRE `<CTEXT>([^<]*)</CTEXT>` IN lv_xml SUBMATCHES DATA(lv_text).
        CHECK sy-subrc = 0.
        REPLACE ALL OCCURRENCES OF `&lt;`   IN lv_text WITH `<`.
        REPLACE ALL OCCURRENCES OF `&gt;`   IN lv_text WITH `>`.
        REPLACE ALL OCCURRENCES OF `&quot;` IN lv_text WITH `"`.
        REPLACE ALL OCCURRENCES OF `&apos;` IN lv_text WITH `'`.
        REPLACE ALL OCCURRENCES OF `&amp;`  IN lv_text WITH `&`.
        INSERT VALUE #( devclass = CONV #( lv_package ) ctext = CONV #( lv_text ) ) INTO TABLE mt_repo_texts.
      ENDLOOP.
    ENDLOOP.
    rt = mt_repo_texts.
  ENDMETHOD.


  METHOD set_package_text.
    " package API: the short text of package.devc.xml, so the next pull finds no difference and does
    " not deserialize (reset) the package; SAVE with P_TRKORR records R3TR DEVC
    DATA lo_package TYPE REF TO if_package.
    DATA(lv_pack) = CONV devclass( i_name ).
    DATA(lt_texts) = repo_texts( ).
    READ TABLE lt_texts INTO DATA(ls_text) WITH TABLE KEY devclass = lv_pack.
    IF sy-subrc <> 0.
      r = fail( `ERROR: no short text in package.devc.xml of the repository` ).
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Package API: short text '{ ls_text-ctext }'| &&
          COND string( WHEN p_trkorr IS NOT INITIAL THEN |, recorded in { p_trkorr }| ).
      RETURN.
    ENDIF.
    cl_package_factory=>load_package( EXPORTING  i_package_name = lv_pack
                                                 i_force_reload = abap_true
                                      IMPORTING  e_package      = lo_package
                                      EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
      r = fail( |ERROR load: { last_message( ) }| ).
      RETURN.
    ENDIF.
    lo_package->set_changeable( EXPORTING  i_changeable = abap_true i_suppress_dialog = abap_true
                                EXCEPTIONS OTHERS = 1 ).
    IF sy-subrc <> 0.
      r = fail( |ERROR lock: { last_message( ) }| ).
      RETURN.
    ENDIF.
    lo_package->set_all_attributes( EXPORTING  i_package_data = VALUE scompkdtln( devclass = lv_pack
                                                                                  ctext    = ls_text-ctext )
                                               i_data_sign    = VALUE scompksign( ctext = abap_true )
                                    EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0.
      r = fail( |ERROR short text: { last_message( ) }| ).
    ELSE.
      lo_package->save( EXPORTING  i_transport_request = p_trkorr i_suppress_dialog = abap_true
                        EXCEPTIONS OTHERS              = 1 ).
      r = COND #( WHEN sy-subrc <> 0 THEN fail( |ERROR save: { last_message( ) }| )
                  ELSE |Package API: short text '{ ls_text-ctext }', recorded in | &&
                       |{ COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }| ).
    ENDIF.
    lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
  ENDMETHOD.


  METHOD set_package_language.
    " package API (as abapGit and CREATE_PACKAGE): the language version via its sign; SAVE with
    " P_TRKORR records R3TR DEVC. SAP refuses a version that does not fit the content - then the error
    " is reported, nothing forced
    DATA lo_package TYPE REF TO if_package.
    DATA(lv_pack) = CONV devclass( i_name ).
    target_attributes( EXPORTING i_devclass = lv_pack IMPORTING es_attr = DATA(ls_new) ).
    DATA(lv_text) = COND string( WHEN ls_new-package_kind = space THEN `Standard ABAP` ELSE `ABAP for Cloud Development` ).
    IF i_test = abap_true.
      r = |Package API: language version { lv_text }| &&
          COND string( WHEN p_trkorr IS NOT INITIAL THEN |, recorded in { p_trkorr }| ).
      RETURN.
    ENDIF.
    cl_package_factory=>load_package( EXPORTING  i_package_name = lv_pack
                                                 i_force_reload = abap_true
                                      IMPORTING  e_package      = lo_package
                                      EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
      r = fail( |ERROR load: { last_message( ) }| ).
      RETURN.
    ENDIF.
    lo_package->set_changeable( EXPORTING  i_changeable = abap_true i_suppress_dialog = abap_true
                                EXCEPTIONS OTHERS = 1 ).
    IF sy-subrc <> 0.
      r = fail( |ERROR lock: { last_message( ) }| ).
      RETURN.
    ENDIF.
    lo_package->set_all_attributes( EXPORTING  i_package_data = VALUE scompkdtln( devclass = lv_pack
                                                                                  packkind = ls_new-package_kind )
                                               i_data_sign    = VALUE scompksign( packkind = abap_true )
                                    EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0.
      r = fail( |ERROR language version: { last_message( ) }| ).
    ELSE.
      lo_package->save( EXPORTING  i_transport_request = p_trkorr i_suppress_dialog = abap_true
                        EXCEPTIONS OTHERS              = 1 ).
      r = COND #( WHEN sy-subrc <> 0 THEN fail( |ERROR save: { last_message( ) }| )
                  ELSE |Package API: language version { lv_text }, recorded in | &&
                       |{ COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }| ).
    ENDIF.
    lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
  ENDMETHOD.


  METHOD save_package_attributes.
    " official package API (like SE21/ADT): software component, transport layer and change
    " recording (the language version: PKG_LANG, SET_PACKAGE_LANGUAGE);
    " SAVE with P_TRKORR records R3TR DEVC, so a transport landscape gets the same attributes. SAP
    " refuses a change that does not fit the content - then the error is reported, nothing forced
    DATA lo_package TYPE REF TO if_package.
    cl_package_factory=>load_package( EXPORTING  i_package_name = i_devclass
                                                 i_force_reload = abap_true
                                      IMPORTING  e_package      = lo_package
                                      EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0 OR lo_package IS NOT BOUND.
      r = fail( |ERROR load: { last_message( ) }| ).
      RETURN.
    ENDIF.
    lo_package->set_changeable( EXPORTING  i_changeable = abap_true i_suppress_dialog = abap_true
                                EXCEPTIONS OTHERS = 1 ).
    IF sy-subrc <> 0.
      r = fail( |ERROR lock: { last_message( ) }| ).
      RETURN.
    ENDIF.
    DATA(lv_root_korr) = tree_recording( ).
    DATA(ls_data) = VALUE scompkdtln( devclass  = i_devclass
                                      dlvunit   = is_attr-dlvunit
                                      pdevclass = is_attr-pdevclass
                                      " change recording as in the root (see FIND_PACKAGE_ATTRIBUTES)
                                      korrflag  = lv_root_korr ).
    DATA(ls_sign) = VALUE scompksign( dlvunit = abap_true pdevclass = abap_true
                                      korrflag = lv_root_korr ).   " only switched on (see above)
    lo_package->set_all_attributes( EXPORTING  i_package_data = ls_data i_data_sign = ls_sign
                                    EXCEPTIONS OTHERS         = 1 ).
    IF sy-subrc <> 0.
      r = fail( |ERROR attributes: { last_message( ) }| ).
    ELSE.
      lo_package->save( EXPORTING  i_transport_request = p_trkorr i_suppress_dialog = abap_true
                        EXCEPTIONS OTHERS              = 1 ).
      r = COND #( WHEN sy-subrc <> 0 THEN fail( |ERROR save: { last_message( ) }| )
                  ELSE |Package API: attributes set, recorded in | &&
                       |{ COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }| ).
    ENDIF.
    lo_package->set_changeable( EXPORTING i_changeable = abap_false EXCEPTIONS OTHERS = 1 ).
  ENDMETHOD.


  METHOD find_fiori_auth.
    " Fiori and authorization content - service groups, SU22 values, technical catalogs, launchpad
    " apps, object types - is in no repository (decision 18.11.): in a repository tree abapGit would
    " try to delete it on every pull. It belongs into P_FAC / P_FACNAC; found anywhere else in the
    " root tree (also in packages of an earlier name, e.g. *_MANUAL) it is moved there
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_pack IN root_tree( ) WHERE ( table_line <> p_fac AND table_line <> p_facnac )
                       ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    CHECK lr_tree IS NOT INITIAL.
    SELECT object, obj_name, devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object IN ('G4BA','SUSH','UIAC','UIAD','NONT','RONT')
        AND devclass IN @lr_tree AND delflag = @space
      INTO TABLE @DATA(lt_objects).
    " launchpad apps (UIAD) only from outside the repositories: a project may deliver them by abapGit
    DATA lr_repo_tree TYPE RANGE OF devclass.
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo) WHERE package IS NOT INITIAL.
      lr_repo_tree = VALUE #( BASE lr_repo_tree FOR lv_sub IN subtree( CONV #( ls_repo-package ) )
                              ( sign = 'I' option = 'EQ' low = lv_sub ) ).
    ENDLOOP.
    LOOP AT lt_objects INTO DATA(ls_object).
      CHECK ls_object-object <> 'UIAD' OR lr_repo_tree IS INITIAL OR ls_object-devclass NOT IN lr_repo_tree.
      DATA(lv_target) = fac_target( ls_object-devclass ).
      CHECK lv_target IS NOT INITIAL.
      add( i_prio = 1 i_kind = c_struct i_category = 'FIORI_AUTH' i_object = ls_object-object
           i_name = ls_object-obj_name i_devclass = ls_object-devclass
           i_info = |Fiori and authorization content in { ls_object-devclass }: belongs into the package for it (not in a repository)|
           i_action = |Move to { lv_target }| ).
    ENDLOOP.
  ENDMETHOD.


  METHOD find_obsolete_packages.
    " empty packages of the root tree that nothing asks for any more - neither the installation
    " descriptor, a repository nor the packages for Fiori and authorization content - e.g. the
    " packages of an earlier name (*_MANUAL) once FIORI_AUTH moved their content. Read from the
    " system, not from names: only the topmost package of an empty subtree is listed, the deletion
    " takes its subpackages along. Without a descriptor nothing is known to be obsolete
    CHECK lcl_descriptor=>gs-repositories IS NOT INITIAL.
    DATA lr_keep TYPE RANGE OF devclass.
    DATA lr_sub  TYPE RANGE OF devclass.
    DATA lt_candidates TYPE tt_devclass.
    lr_keep = VALUE #( FOR lv_known IN known_packages( ) ( sign = 'I' option = 'EQ' low = lv_known ) ).
    LOOP AT root_tree( ) INTO DATA(lv_pack) WHERE table_line NOT IN lr_keep.
      DATA(lt_sub) = subtree( lv_pack ).
      lr_sub = VALUE #( FOR lv_sub IN lt_sub ( sign = 'I' option = 'EQ' low = lv_sub ) ).
      " a package that is still needed below it, or any object in the subtree: not obsolete
      LOOP AT lt_sub TRANSPORTING NO FIELDS WHERE table_line IN lr_keep.
        EXIT.
      ENDLOOP.
      CHECK sy-subrc <> 0.
      SELECT COUNT(*) FROM tadir
        WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_sub AND delflag = @space
        INTO @DATA(lv_objects).
      CHECK lv_objects = 0.
      APPEND lv_pack TO lt_candidates.
    ENDLOOP.
    LOOP AT lt_candidates INTO lv_pack.
      SELECT SINGLE parentcl FROM tdevc WHERE devclass = @lv_pack INTO @DATA(lv_parent).
      CHECK NOT line_exists( lt_candidates[ table_line = lv_parent ] ).
      add( i_prio = 1 i_kind = c_struct i_category = 'PKG_OBSOLETE' i_object = 'DEVC' i_name = CONV #( lv_pack )
           i_devclass = lv_pack
           i_info = |Empty package { lv_pack } ({ lines( subtree( lv_pack ) ) } incl. subpackages): not in the | &&
                    |installation descriptor, no repository, no package for Fiori and authorization content|
           i_action = 'Delete package(s)' ).
      CLEAR lv_parent.
    ENDLOOP.
  ENDMETHOD.


  METHOD known_packages.
    rt = VALUE #( ( p_all ) ).
    LOOP AT expected_packages( ) INTO DATA(ls_expected).
      APPEND ls_expected-devclass TO rt.
    ENDLOOP.
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo) WHERE package IS NOT INITIAL.
      APPEND LINES OF subtree( CONV #( ls_repo-package ) ) TO rt.
    ENDLOOP.
    SORT rt BY table_line.
    DELETE ADJACENT DUPLICATES FROM rt COMPARING table_line.
  ENDMETHOD.


  METHOD fac_target.
    " a package of the descriptor structure: by the language version the descriptor gives it - a pull
    " can reset the package (abapGit deserializes package.devc.xml: Standard ABAP, HOME, no parent)
    " and the package repair (prio 1) must not be blocked by a wrong FAC_MISSING (prio 0)
    DATA(lt_expected) = expected_packages( ).
    IF line_exists( lt_expected[ devclass = i_devclass ] ).
      r = COND #( WHEN is_standard( i_devclass ) = abap_true THEN p_facnac ELSE p_fac ).
      RETURN.
    ENDIF.
    " otherwise by the language version the package really has (e.g. a package of an earlier name):
    " Standard ABAP content needs the Standard ABAP package
    SELECT SINGLE package_kind FROM tdevc WHERE devclass = @i_devclass INTO @DATA(lv_kind).
    r = COND #( WHEN sy-subrc = 0 AND lv_kind = space THEN p_facnac
                WHEN sy-subrc = 0                     THEN p_fac
                WHEN is_standard( i_devclass ) = abap_true THEN p_facnac
                ELSE p_fac ).
  ENDMETHOD.


  METHOD move_object.
    CALL FUNCTION 'TR_TADIR_INTERFACE'
      EXPORTING
        wi_test_modus     = i_test
        wi_tadir_pgmid    = 'R3TR'
        wi_tadir_object   = i_object
        wi_tadir_obj_name = i_name
        wi_tadir_devclass = i_target
      EXCEPTIONS
        OTHERS            = 1.
    IF sy-subrc = 0.
      r = |{ COND string( WHEN i_test = abap_true THEN `Possible:` ELSE `Moved:` ) } { i_target }|.
    ELSE.
      r = fail( |ERROR: { last_message( ) }| ).
    ENDIF.
  ENDMETHOD.


  METHOD derive_object_names.
    " exact names instead of patterns: every object the repositories deliver (installed or not yet),
    " so the checks also find them outside the package tree - without a list in the descriptor
    DATA lt_names TYPE string_table.
    DATA(lv_pool) = git_pool( ).
    CHECK lv_pool IS NOT INITIAL.
    git_credentials( IMPORTING e_user = DATA(lv_user) e_token = DATA(lv_token) ).
    LOOP AT repo_catalog( ) INTO DATA(ls_repo).
      CHECK repo_registered( ls_repo-package ) = abap_true.
      PERFORM repo_object_names IN PROGRAM (lv_pool) USING ls_repo-package lv_user lv_token CHANGING lt_names.
    ENDLOOP.
    s_pref[] = VALUE #( FOR lv_name IN lt_names ( sign = 'I' option = 'EQ' low = lv_name ) ).
  ENDMETHOD.


  METHOD verify.
    " only after a real installation: a test run changes nothing that would need a check
    CHECK p_inst = abap_true AND p_test = abap_false AND p_verify = abap_true.
    LOOP AT repo_catalog( ) INTO DATA(ls_repo).
      CHECK package_exists( ls_repo-package ) = abap_true.
      verify_unit( ls_repo ).
      verify_atc( ls_repo ).
    ENDLOOP.
  ENDMETHOD.


  METHOD verify_unit.
    DATA lr_tree TYPE RANGE OF devclass.
    DATA lt_keys TYPE cl_aucv_task=>ty_object_directory_elements.
    lr_tree = VALUE #( FOR lv_pkg IN subtree( is_repo-package ) ( sign = 'I' option = 'EQ' low = lv_pkg ) ).
    SELECT object, obj_name FROM tadir
      WHERE pgmid = 'R3TR' AND object IN ('CLAS', 'PROG', 'FUGR') AND devclass IN @lr_tree AND delflag = @space
      INTO TABLE @DATA(lt_tadir).
    LOOP AT lt_tadir INTO DATA(ls_tadir).
      INSERT VALUE #( object = ls_tadir-object obj_name = ls_tadir-obj_name ) INTO TABLE lt_keys.
    ENDLOOP.
    DATA(lo_listener) = NEW lcl_aunit_listener( ).
    DATA(lv_classes) = 0.
    DATA(lv_error) = ``.
    TRY.
        " harmless only: the kit may run in the main development system of a customer
        DATA(lo_task) = cl_aucv_task=>create( i_listener              = lo_listener
                                             i_max_risk_level        = if_aunit_task=>c_risk_level-harmless
                                             i_max_duration_category = if_aunit_task=>c_duration_category-long ).
        lv_classes = lo_task->add_associated_unit_tests( lt_keys ).
        IF lv_classes > 0.
          lo_task->run( if_aunit_task=>c_run_mode-catch_short_dump ).
        ENDIF.
      CATCH cx_root INTO DATA(lx_unit).
        lv_error = exception_text( lx_unit ).
    ENDTRY.
    DATA(lv_failed) = xsdbool( lv_error IS NOT INITIAL OR lo_listener->mv_failures > 0 ).
    add( i_kind = c_install i_category = 'VERIFY_UNIT' i_object = 'DEVC' i_name = CONV #( is_repo-package )
         i_ok   = xsdbool( lv_failed = abap_false AND lo_listener->mv_methods > 0 )
         i_info = COND #( WHEN lv_error IS NOT INITIAL
                            THEN |{ is_repo-name }: unit tests could not run|
                          WHEN lo_listener->mv_methods = 0
                            THEN |{ is_repo-name }: no unit tests with risk level harmless|
                          WHEN lo_listener->mv_failures = 0
                            THEN |{ is_repo-name }: { lo_listener->mv_methods } unit test(s) passed | &&
                                 |({ lv_classes } test class(es))| &&
                                 COND string( WHEN lo_listener->mv_skipped > 0
                                              THEN |, { lo_listener->mv_skipped } skipped or tolerable| )
                          ELSE |{ is_repo-name }: { lo_listener->mv_failures } failure(s) in | &&
                               |{ lo_listener->mv_methods } unit test(s)| ) ).
    IF lv_failed = abap_true.
      ASSIGN mt_issues[ lines( mt_issues ) ] TO FIELD-SYMBOL(<ls_unit>).
      <ls_unit>-result = COND #( WHEN lv_error IS NOT INITIAL THEN |ERROR: { lv_error }|
                                 ELSE |ERROR: { concat_lines_of( table = lo_listener->mt_texts sep = ` / ` ) }| ).
      <ls_unit>-status = c_failed.
    ENDIF.
  ENDMETHOD.


  METHOD verify_atc.
    DATA lr_tree TYPE RANGE OF devclass.
    DATA lt_keys TYPE if_satc_object_set=>ty_object_keys.
    DATA lt_findings TYPE if_satc_api_result=>ty_findings.
    lr_tree = VALUE #( FOR lv_pkg IN subtree( is_repo-package ) ( sign = 'I' option = 'EQ' low = lv_pkg ) ).
    SELECT object, obj_name, devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_tree AND delflag = @space
      INTO TABLE @DATA(lt_tadir).
    LOOP AT lt_tadir INTO DATA(ls_tadir).
      INSERT VALUE #( obj_name = ls_tadir-obj_name obj_type = ls_tadir-object ) INTO TABLE lt_keys.
    ENDLOOP.
    DATA(lv_error) = ``.
    DATA(lv_variant_error) = ``.
    DATA(lv_objects) = 0.
    TRY.
        " released ATC API: works with check variants of SCI and of type CHKV (newer releases); the
        " object set contains the checkable objects of the list only, the variant is the system default
        DATA(lo_api) = cl_satc_api=>create_api_factory( ).
        " the API ends with a short dump (no exception) when the system default variant is missing or
        " broken: check it first and leave ATC out with a hint - a system setting, not the installation
        CAST if_satc_ac_config_ci( NEW cl_satc_ac_config_ci( ) )->get_ci_check_variant( IMPORTING e_name = DATA(lv_variant) ).
        TRY.
            lo_api->get_check_variant_by_name( lv_variant ).
          CATCH cx_satc_api INTO DATA(lx_variant).
            lv_variant_error = |System default check variant { lv_variant } not usable ({ exception_text( lx_variant ) }) | &&
                               `- ATC left out; set a valid default variant in transaction ATC (Setup)`.
        ENDTRY.
        IF lv_variant_error IS INITIAL.
          DATA(lo_set) = lo_api->create_object_set_for_list( lt_keys ).
          lv_objects = lines( lo_set->get_object_keys( ) ).
          DATA(lo_config) = lo_api->create_run_configuration( lo_set ).
          lo_config->set_description( CONV #( |ABAP Installation Kit: { is_repo-name }| ) ).
          lt_findings = lo_api->create_run( lo_config )->run( )->get_findings( ).
        ENDIF.
      CATCH cx_root INTO DATA(lx_atc).
        lv_error = exception_text( lx_atc ).
    ENDTRY.
    IF lv_variant_error IS NOT INITIAL.
      add( i_kind = c_install i_category = 'VERIFY_ATC' i_object = 'DEVC' i_name = CONV #( is_repo-package )
           i_warn = abap_true i_info = |{ is_repo-name }: { lv_variant_error }| ).
      RETURN.
    ENDIF.
    DATA(lv_p1) = 0.
    DATA(lv_p1_std) = 0.
    DATA(lv_p2) = 0.
    DATA(lv_p3) = 0.
    DATA lt_p1_objects TYPE string_table.
    LOOP AT lt_findings INTO DATA(ls_finding) WHERE exemption_status = if_satc_api_result=>exemption_status-unresolved.
      CASE ls_finding-severity.
        WHEN if_ci_atc_check=>finding_severities-error.
          lv_p1 += 1.
          IF is_standard( ls_finding-package ) = abap_true.
            lv_p1_std += 1.
          ELSEIF NOT line_exists( lt_p1_objects[ table_line = CONV string( ls_finding-object-name ) ] )
             AND lines( lt_p1_objects ) < 5.
            APPEND CONV string( ls_finding-object-name ) TO lt_p1_objects.
          ENDIF.
        WHEN if_ci_atc_check=>finding_severities-warning.
          lv_p2 += 1.
        WHEN OTHERS.
          lv_p3 += 1.
      ENDCASE.
    ENDLOOP.
    add( i_kind = c_install i_category = 'VERIFY_ATC' i_object = 'DEVC' i_name = CONV #( is_repo-package )
         i_ok   = xsdbool( lv_error IS INITIAL AND lv_p1 = 0 )
         i_warn = xsdbool( lv_error IS INITIAL AND lv_p1 > 0 )
         i_info = COND #( WHEN lv_error IS NOT INITIAL
                            THEN |{ is_repo-name }: ATC could not run|
                          ELSE |{ is_repo-name }: ATC { lv_p1 } priority 1| &&
                               COND string( WHEN lv_p1_std > 0 THEN | ({ lv_p1_std } in Standard ABAP objects)| ) &&
                               |, { lv_p2 } priority 2, { lv_p3 } priority 3 in { lv_objects } object(s)| &&
                               COND string( WHEN lt_p1_objects IS NOT INITIAL
                                            THEN |; priority 1 in { concat_lines_of( table = lt_p1_objects sep = `, ` ) }| ) ) ).
    IF lv_error IS NOT INITIAL.
      ASSIGN mt_issues[ lines( mt_issues ) ] TO FIELD-SYMBOL(<ls_atc>).
      <ls_atc>-result = |ERROR: { lv_error }|.
      <ls_atc>-status = c_failed.
    ENDIF.
  ENDMETHOD.


  METHOD repo_catalog.
    " installation order = order of the installation descriptor (ABAP-PRC: tools first - decoupled,
    " nothing depends on them -, core, demos and tests); selected in the repository popup or S_REPO
    DATA(lv_step) = 0.
    LOOP AT lcl_descriptor=>gs-repositories INTO DATA(ls_repo) WHERE package IS NOT INITIAL.
      lv_step += 1.
      APPEND VALUE #( step     = lv_step
                      name     = condense( ls_repo-name )
                      url      = condense( ls_repo-url )
                      package  = ls_repo-package
                      depends  = ls_repo-depends_on
                      optional = ls_repo-optional
                      text     = ls_repo-description
                      selected = xsdbool( line_exists( mt_repo_sel[ table_line = to_upper( ls_repo-name ) ] ) ) )
             TO rt.
    ENDLOOP.
  ENDMETHOD.


  METHOD repo_selected.
    r = xsdbool( mt_repo_sel IS NOT INITIAL ).
  ENDMETHOD.


  METHOD abapgit_installed.
    SELECT SINGLE @abap_true FROM seoclass WHERE clsname = 'ZCL_ABAPGIT_REPO_SRV' INTO @r.
  ENDMETHOD.


  METHOD git_credentials.
    " public repositories need no login; a private one goes through the SM59 destination P_GITDST
    " (abapGit user exit, GIT_EXIT) - the kit itself never has a token
    CLEAR: e_user, e_token.
  ENDMETHOD.


  METHOD find_git_login.
    " private repositories: the GitHub token stays in the SM59 destination (secure store). The kit
    " tests the destination with a read of the entry repository and makes abapGit use it
    DATA lo_client  TYPE REF TO if_http_client.
    DATA lv_code    TYPE i.
    DATA lv_reason  TYPE string.
    DATA lv_message TYPE string.
    DATA(lv_dest) = CONV rfcdest( to_upper( condense( p_gitdst ) ) ).
    DATA(lv_setup) = `(type G, host github.com, port 443, SSL active with ANONYM, basic authentication: GitHub user, ` &&
                     `token with read access as password)`.
    " only these repositories go through the destination - public ones (e.g. of other products)
    " stay without login, so an expired token cannot stop them
    LOOP AT it_urls INTO DATA(lv_url).
      DATA(lv_norm) = git_url( lv_url ).
      IF lv_norm CP 'https://github.com/*' AND NOT line_exists( mt_git_urls[ table_line = lv_norm ] ).
        APPEND lv_norm TO mt_git_urls.
      ENDIF.
    ENDLOOP.
    IF i_dest_test = abap_false.
      SELECT SINGLE rfcdest FROM rfcdes WHERE rfcdest = @lv_dest INTO @DATA(lv_known).
      CHECK sy-subrc = 0.
    ELSE.
    SELECT SINGLE rfctype FROM rfcdes WHERE rfcdest = @lv_dest INTO @DATA(lv_type).
    DATA(lv_found) = xsdbool( sy-subrc = 0 ).
    IF lv_found = abap_false OR lv_type <> 'G'.
      add( i_prio = 0 i_kind = c_install i_category = 'GIT_DEST' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |SM59 destination { lv_dest } { COND string( WHEN lv_found = abap_false THEN `missing`
                                                                 ELSE |has type { lv_type }, not G| ) }: | &&
                    |create it in SM59 { lv_setup }| ).
      RETURN.
    ENDIF.

    " connection test: what abapGit asks first for every pull (the entry repository's references)
    DATA(lv_entry) = condense( CONV string( p_url ) ).
    FIND PCRE `^https://github\.com/([^/]+)/([^/]+?)(\.git)?/?$` IN lv_entry IGNORING CASE
      SUBMATCHES DATA(lv_owner) DATA(lv_repo).
    IF sy-subrc = 0.
      cl_http_client=>create_by_destination( EXPORTING  destination = lv_dest
                                             IMPORTING  client      = lo_client
                                             EXCEPTIONS OTHERS      = 1 ).
      IF sy-subrc <> 0 OR lo_client IS NOT BOUND.
        add( i_prio = 0 i_kind = c_install i_category = 'GIT_DEST' i_object = 'DEVC' i_name = CONV #( p_all )
             i_info = |SM59 destination { lv_dest } not usable (rc { sy-subrc }): check it in SM59 { lv_setup }| ).
        RETURN.
      ENDIF.
      lo_client->propertytype_logon_popup = if_http_client=>co_disabled.
      lo_client->request->set_method( 'GET' ).
      cl_http_utility=>set_request_uri( request = lo_client->request
                                        uri     = |/{ lv_owner }/{ lv_repo }.git/info/refs?service=git-upload-pack| ).
      lo_client->send( EXCEPTIONS OTHERS = 1 ).
      IF sy-subrc = 0.
        lo_client->receive( EXCEPTIONS OTHERS = 1 ).
      ENDIF.
      IF sy-subrc <> 0.
        lo_client->get_last_error( IMPORTING message = lv_message ).
        lo_client->close( EXCEPTIONS OTHERS = 1 ).
        add( i_prio = 0 i_kind = c_install i_category = 'GIT_DEST' i_object = 'DEVC' i_name = CONV #( p_all )
             i_info = |SM59 destination { lv_dest }: github.com not reached - { lv_message } (SSL: STRUST, client ANONYM)| ).
        RETURN.
      ENDIF.
      lo_client->response->get_status( IMPORTING code = lv_code reason = lv_reason ).
      lo_client->close( EXCEPTIONS OTHERS = 1 ).
      IF lv_code <> 200.
        add( i_prio = 0 i_kind = c_install i_category = 'GIT_DEST' i_object = 'DEVC' i_name = CONV #( p_all )
             i_info = |SM59 destination { lv_dest }: GitHub answers HTTP { lv_code } { lv_reason } for { lv_owner }/{ lv_repo }| &&
                      |{ COND string( WHEN lv_code = 401 OR lv_code = 403 OR lv_code = 404
                                      THEN ` - token invalid, expired or without read access to the repository` ) }| ).
        RETURN.
      ENDIF.
    ENDIF.
    ENDIF.

    " abapGit's user exit: none yet -> the kit creates it; the kit's own for another destination ->
    " adapted; a foreign one is never changed. Prio 1: blocks only while open - prio 0 would block the
    " whole run even after the exit was created
    SELECT SINGLE clsname FROM seoclass WHERE clsname = @c_git_exit INTO @DATA(lv_exit).
    IF sy-subrc <> 0.
      add( i_prio = 1 i_kind = c_install i_category = 'GIT_EXIT' i_object = 'CLAS' i_name = CONV #( c_git_exit )
           i_info = |No abapGit user exit: abapGit would read the private repositories without the destination { lv_dest }|
           i_action = 'Create abapGit exit ($TMP)' ).
      RETURN.
    ENDIF.
    SELECT SINGLE descript FROM seoclasstx WHERE clsname = @c_git_exit INTO @DATA(lv_text).
    SELECT SINGLE attvalue FROM seocompodf
      WHERE clsname = @c_git_exit AND cmpname = 'C_DESTINATION' INTO @DATA(lv_value).
    IF lv_text CP 'ZAIK*'.
      DATA(lt_have) = git_exit_repos( ).
      DATA(lv_missing) = ``.
      LOOP AT mt_git_urls INTO DATA(lv_need).
        IF NOT line_exists( lt_have[ table_line = lv_need ] ).
          lv_missing = |{ lv_missing } { lv_need }|.
        ENDIF.
      ENDLOOP.
      IF lv_value NS |'{ lv_dest }'|.
        add( i_prio = 1 i_kind = c_install i_category = 'GIT_EXIT' i_object = 'CLAS' i_name = CONV #( c_git_exit )
             i_info = |abapGit user exit of the kit uses destination { lv_value }, not { lv_dest }|
             i_action = 'Adapt abapGit exit ($TMP)' ).
      ELSEIF lv_missing IS NOT INITIAL.
        add( i_prio = 1 i_kind = c_install i_category = 'GIT_EXIT' i_object = 'CLAS' i_name = CONV #( c_git_exit )
             i_info = |abapGit user exit of the kit does not route{ lv_missing } through { lv_dest }|
             i_action = 'Adapt abapGit exit ($TMP)' ).
      ENDIF.
    ELSEIF lv_value NS |'{ lv_dest }'|.
      add( i_prio = 0 i_kind = c_install i_category = 'GIT_EXIT' i_object = 'CLAS' i_name = CONV #( c_git_exit )
           i_info = |Own abapGit user exit ({ lv_text }): the kit does not change it - in its method | &&
                    |CREATE_HTTP_CLIENT return cl_http_client=>create_by_destination( '{ lv_dest }' ) for the | &&
                    |private repositories| ).
    ENDIF.
  ENDMETHOD.


  METHOD git_url.
    r = to_lower( condense( CONV string( i_url ) ) ).
    IF r CP '*/'.
      r = substring( val = r len = strlen( r ) - 1 ).
    ENDIF.
    IF r CP '*.git'.
      r = substring( val = r len = strlen( r ) - 4 ).
    ENDIF.
  ENDMETHOD.


  METHOD git_exit_repos.
    " the list of the loaded class: after a change in this run the run itself extends it (CREATE_GIT_EXIT)
    FIELD-SYMBOLS <lt_repos> TYPE string_table.
    TRY.
        DATA(lv_attr) = |{ c_git_exit }=>GT_REPOS|.
        ASSIGN (lv_attr) TO <lt_repos>.
        IF sy-subrc = 0.
          rt = <lt_repos>.
        ENDIF.
      CATCH cx_root ##CATCH_ALL.
        CLEAR rt.   " exit of an earlier kit version without list
    ENDTRY.
  ENDMETHOD.


  METHOD git_exit_source.
    DATA(lv_dest) = to_upper( condense( CONV string( p_gitdst ) ) ).
    rt = VALUE #(
      ( `"! abapGit user exit, generated by ZAIK_INSTALL_AND_REPAIR (GIT_EXIT): requests to the private` )
      ( `"! repositories GT_REPOS go through the SM59 destination C_DESTINATION - the GitHub token stays in` )
      ( `"! the SAP secure store. Every other repository (public ones) without login, as without the exit.` )
      ( `"! Remove: delete this class (SE24).` )
      ( `CLASS zcl_abapgit_user_exit DEFINITION PUBLIC FINAL CREATE PUBLIC.` )
      ( `  PUBLIC SECTION.` )
      ( `    INTERFACES zif_abapgit_exit.` )
      ( |    CONSTANTS c_destination TYPE rfcdest VALUE '{ lv_dest }'.| )
      ( `    "! repositories routed through the destination (https://github.com/owner/name, lower case)` )
      ( `    CLASS-DATA gt_repos TYPE string_table.` )
      ( `    CLASS-METHODS class_constructor.` )
      ( `ENDCLASS.` )
      ( `` )
      ( `CLASS zcl_abapgit_user_exit IMPLEMENTATION.` )
      ( `  METHOD class_constructor.` )
      ( `    gt_repos = VALUE #(` ) ).
    LOOP AT it_repos INTO DATA(lv_repo).
      APPEND |      ( `{ lv_repo }` )| TO rt.
    ENDLOOP.
    APPEND LINES OF VALUE string_table(
      ( `    ).` )
      ( `  ENDMETHOD.` )
      ( `  METHOD zif_abapgit_exit~create_http_client.` )
      ( `    DATA(lv_url) = to_lower( condense( iv_url ) ).` )
      ( `    IF lv_url CP '*/'.` )
      ( `      lv_url = substring( val = lv_url len = strlen( lv_url ) - 1 ).` )
      ( `    ENDIF.` )
      ( `    IF lv_url CP '*.git'.` )
      ( `      lv_url = substring( val = lv_url len = strlen( lv_url ) - 4 ).` )
      ( `    ENDIF.` )
      ( `    CHECK line_exists( gt_repos[ table_line = lv_url ] ).` ) ) TO rt.
    APPEND LINES OF VALUE string_table(
      ( `    SELECT SINGLE rfcdest FROM rfcdes WHERE rfcdest = @c_destination AND rfctype = 'G'` )
      ( `      INTO @DATA(lv_destination).` )
      ( `    CHECK sy-subrc = 0.` )
      ( `    cl_http_client=>create_by_destination( EXPORTING  destination = lv_destination` )
      ( `                                           IMPORTING  client      = ri_client` )
      ( `                                           EXCEPTIONS OTHERS      = 1 ).` )
      ( `    IF sy-subrc <> 0.` )
      ( `      zcx_abapgit_exception=>raise( |SM59 destination { lv_destination } not usable (rc { sy-subrc })| ).` )
      ( `    ENDIF.` )
      ( `  ENDMETHOD.` ) ) TO rt.
    " the other methods of the interface: empty (abapGit then uses its defaults)
    SELECT cmpname FROM seocompo
      WHERE clsname = 'ZIF_ABAPGIT_EXIT' AND cmptype = '1' AND cmpname <> 'CREATE_HTTP_CLIENT'
      ORDER BY cmpname INTO TABLE @DATA(lt_methods).
    LOOP AT lt_methods INTO DATA(ls_method).
      APPEND |  METHOD zif_abapgit_exit~{ to_lower( ls_method-cmpname ) }.| TO rt.
      APPEND `  ENDMETHOD.` TO rt.
    ENDLOOP.
    APPEND `ENDCLASS.` TO rt.
  ENDMETHOD.


  METHOD create_git_exit.
    " abapGit's own class API (called dynamically, no static dependency): create the class, write the
    " source, activate - in $TMP, not transported
    DATA lo_fnc   TYPE REF TO object.
    DATA ls_props TYPE vseoclass.
    DATA ls_key   TYPE seoclskey.
    DATA lt_objects TYPE tt_inactive.
    DATA(lv_dest) = to_upper( condense( CONV string( p_gitdst ) ) ).
    " the repositories of the kit's exit so far (other products) and those of this run
    DATA(lt_repos) = git_exit_repos( ).
    LOOP AT mt_git_urls INTO DATA(lv_need).
      IF NOT line_exists( lt_repos[ table_line = lv_need ] ).
        APPEND lv_need TO lt_repos.
      ENDIF.
    ENDLOOP.
    SORT lt_repos.
    IF i_test = abap_true.
      r = |Create or adapt class { c_git_exit } in $TMP: through destination { lv_dest } for { lines( lt_repos ) } private repositor(y/ies)|.
      RETURN.
    ENDIF.
    DATA(lt_source) = git_exit_source( lt_repos ).
    ls_props-clsname  = c_git_exit.
    ls_props-langu    = sy-langu.
    ls_props-descript = |ZAIK: abapGit exit, GitHub via SM59 { lv_dest }|.
    ls_props-exposure = '2'.
    ls_props-state    = '1'.
    ls_props-clsccincl = abap_true.
    ls_props-fixpt    = abap_true.
    ls_props-unicode  = abap_true.
    ls_key-clsname    = c_git_exit.
    TRY.
        CREATE OBJECT lo_fnc TYPE ('ZCL_ABAPGIT_OO_CLASS').
        CALL METHOD lo_fnc->('ZIF_ABAPGIT_OO_OBJECT_FNC~CREATE')
          EXPORTING iv_check      = abap_false
                    iv_package    = '$TMP'
          CHANGING  cg_properties = ls_props.
        CALL METHOD lo_fnc->('ZIF_ABAPGIT_OO_OBJECT_FNC~DESERIALIZE_SOURCE')
          EXPORTING is_key     = ls_key
                    it_source  = lt_source
                    iv_package = '$TMP'
                    iv_version = 'X'.
      CATCH cx_root INTO DATA(lx_error).
        ROLLBACK WORK.
        r = fail( |ERROR: { c_git_exit } not created: { lx_error->get_text( ) }| ).
        RETURN.
    ENDTRY.
    COMMIT WORK.
    SELECT * FROM dwinactiv WHERE obj_name LIKE 'ZCL_ABAPGIT_USER_EXIT%' AND uname = @sy-uname
      INTO CORRESPONDING FIELDS OF TABLE @lt_objects.
    IF lt_objects IS NOT INITIAL.
      CALL FUNCTION 'RS_WORKING_OBJECTS_ACTIVATE'
        EXPORTING
          activate_ddic_objects = abap_false
          with_popup            = abap_false
          ui_decoupled          = abap_true
        TABLES
          objects               = lt_objects
        EXCEPTIONS
          OTHERS                = 1.
      COMMIT WORK.
    ENDIF.
    SELECT COUNT(*) FROM dwinactiv WHERE obj_name LIKE 'ZCL_ABAPGIT_USER_EXIT%'.
    IF sy-dbcnt > 0.
      r = fail( |ERROR: { c_git_exit } created but still inactive - activate it in SE24| ).
      RETURN.
    ENDIF.
    " this session keeps the class version it loaded before (e.g. while reading the descriptor):
    " extend its list, so the new repositories go through the destination in this run already
    FIELD-SYMBOLS <lt_live> TYPE string_table.
    TRY.
        DATA(lv_attr) = |{ c_git_exit }=>GT_REPOS|.
        ASSIGN (lv_attr) TO <lt_live>.
        IF sy-subrc = 0.
          LOOP AT lt_repos INTO lv_need.
            IF NOT line_exists( <lt_live>[ table_line = lv_need ] ).
              APPEND lv_need TO <lt_live>.
            ENDIF.
          ENDLOOP.
        ENDIF.
      CATCH cx_root ##CATCH_ALL.
        CLEAR r.   " loaded version of an earlier kit without list: routes every github.com request
    ENDTRY.
    r = |Class { c_git_exit } active in $TMP: through destination { lv_dest } for { lines( lt_repos ) } private repositor(y/ies)|.
  ENDMETHOD.


  METHOD git_pool.
    " The abapGit API is called statically typed from a subroutine pool generated at runtime:
    " the kit stays a single source without a static dependency on abapGit. Only the abapGit API
    " is used (repository service, pull with checks) - no own (de)serialization.
    DATA lv_message TYPE c LENGTH 240.
    DATA lv_line    TYPE i.

    IF mv_pool IS NOT INITIAL OR mv_pool_error IS NOT INITIAL.
      r = mv_pool.
      RETURN.
    ENDIF.

    DATA(lt_code) = VALUE string_table(
      ( `PROGRAM.` )
      ( `FORM get_repo USING iv_package TYPE devclass iv_user TYPE string iv_token TYPE string` )
      ( `             CHANGING ci_repo TYPE REF TO zif_abapgit_repo cv_error TYPE string.` )
      ( `  DATA lt_list   TYPE zif_abapgit_repo_srv=>ty_repo_list.` )
      ( `  DATA li_repo   TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA li_online TYPE REF TO zif_abapgit_repo_online.` )
      ( `  DATA lv_url    TYPE string.` )
      ( `  DATA lx_error  TYPE REF TO zcx_abapgit_exception.` )
      ( `  CLEAR ci_repo.` )
      ( `  TRY.` )
      ( `      lt_list = zcl_abapgit_repo_srv=>get_instance( )->list( ).` )
      ( `      LOOP AT lt_list INTO li_repo.` )
      ( `        IF li_repo->get_package( ) = iv_package AND li_repo->is_offline( ) = abap_false.` )
      ( `          ci_repo = li_repo.` )
      ( `          EXIT.` )
      ( `        ENDIF.` )
      ( `      ENDLOOP.` )
      ( `      IF ci_repo IS BOUND AND iv_token IS NOT INITIAL.` )
      ( `        li_online ?= ci_repo.` )
      ( `        lv_url = li_online->get_url( ).` )
      ( `        zcl_abapgit_login_manager=>set_basic( iv_uri = lv_url iv_username = iv_user iv_password = iv_token ).` )
      ( `      ENDIF.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `ENDFORM.` )
      ( `FORM repo_info USING iv_package TYPE devclass` )
      ( `              CHANGING cv_found TYPE abap_bool cv_url TYPE string cv_branch TYPE string cv_error TYPE string.` )
      ( `  DATA li_repo   TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA li_online TYPE REF TO zif_abapgit_repo_online.` )
      ( `  DATA lv_empty  TYPE string.` )
      ( `  PERFORM get_repo USING iv_package lv_empty lv_empty CHANGING li_repo cv_error.` )
      ( `  IF li_repo IS BOUND.` )
      ( `    li_online ?= li_repo.` )
      ( `    cv_found  = abap_true.` )
      ( `    cv_url    = li_online->get_url( ).` )
      ( `    cv_branch = li_online->get_selected_branch( ).` )
      ( `  ENDIF.` )
      ( `ENDFORM.` )
      ( `FORM repo_register USING iv_package TYPE devclass iv_url TYPE string iv_user TYPE string iv_token TYPE string` )
      ( `                  CHANGING cv_error TYPE string.` )
      ( `  DATA lx_error TYPE REF TO zcx_abapgit_exception.` )
      ( `  TRY.` )
      ( `      IF iv_token IS NOT INITIAL.` )
      ( `        zcl_abapgit_login_manager=>set_basic( iv_uri = iv_url iv_username = iv_user iv_password = iv_token ).` )
      ( `      ENDIF.` )
      ( `      zcl_abapgit_repo_srv=>get_instance( )->new_online(` )
      ( `        iv_url            = iv_url` )
      ( `        iv_branch_name    = 'refs/heads/main'` )
      ( `        iv_package        = iv_package` )
      ( `        iv_folder_logic   = zif_abapgit_dot_abapgit=>c_folder_logic-full` )
      ( `        iv_abap_lang_vers = zif_abapgit_dot_abapgit=>c_abap_language_version-undefined ).` )
      ( `      COMMIT WORK.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `ENDFORM.` )
      ( `FORM repo_exclude USING iv_package TYPE devclass it_sub TYPE string_table iv_apply TYPE abap_bool` )
      ( `                 CHANGING ct_missing TYPE string_table cv_error TYPE string.` )
      ( `  DATA li_repo     TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA ls_settings TYPE zif_abapgit_persistence=>ty_repo-local_settings.` )
      ( `  DATA lv_sub      TYPE string.` )
      ( `  DATA lv_devclass TYPE devclass.` )
      ( `  DATA lv_path     TYPE string.` )
      ( `  DATA lv_empty    TYPE string.` )
      ( `  DATA lx_error    TYPE REF TO zcx_abapgit_exception.` )
      ( `  CLEAR ct_missing.` )
      ( `  PERFORM get_repo USING iv_package lv_empty lv_empty CHANGING li_repo cv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  TRY.` )
      ( `      ls_settings = li_repo->get_local_settings( ).` )
      ( `      LOOP AT it_sub INTO lv_sub.` )
      ( `        lv_devclass = lv_sub.` )
      ( `        lv_path = zcl_abapgit_folder_logic=>get_instance( )->package_to_path(` )
      ( `          iv_top = iv_package io_dot = li_repo->get_dot_abapgit( ) iv_package = lv_devclass ).` )
      ( `        CONCATENATE lv_path '*' INTO lv_path.` )
      ( `        READ TABLE ls_settings-exclude_remote_paths WITH KEY table_line = lv_path TRANSPORTING NO FIELDS.` )
      ( `        IF sy-subrc <> 0.` )
      ( `          APPEND lv_path TO ct_missing.` )
      ( `          APPEND lv_path TO ls_settings-exclude_remote_paths.` )
      ( `        ENDIF.` )
      ( `      ENDLOOP.` )
      ( `      IF iv_apply = abap_true AND ct_missing IS NOT INITIAL.` )
      ( `        li_repo->set_local_settings( ls_settings ).` )
      ( `        COMMIT WORK.` )
      ( `      ENDIF.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `ENDFORM.` )
      ( `FORM objects_delete USING it_objects TYPE string_table iv_trkorr TYPE trkorr` )
      ( `                   CHANGING ct_messages TYPE string_table cv_error TYPE string.` )
      ( `  DATA lt_tadir    TYPE zif_abapgit_definitions=>ty_tadir_tt.` )
      ( `  DATA ls_tadir    TYPE zif_abapgit_definitions=>ty_tadir.` )
      ( `  DATA ls_checks   TYPE zif_abapgit_definitions=>ty_delete_checks.` )
      ( `  DATA li_log      TYPE REF TO zif_abapgit_log.` )
      ( `  DATA lt_messages TYPE zif_abapgit_log=>ty_log_outs.` )
      ( `  DATA ls_message  TYPE zif_abapgit_log=>ty_log_out.` )
      ( `  DATA lv_entry    TYPE string.` )
      ( `  DATA lv_line     TYPE string.` )
      ( `  DATA lx_error    TYPE REF TO zcx_abapgit_exception.` )
      ( `  LOOP AT it_objects INTO lv_entry.` )
      ( `    CLEAR ls_tadir.` )
      ( `    ls_tadir-pgmid = 'R3TR'.` )
      ( `    SPLIT lv_entry AT '|' INTO ls_tadir-object ls_tadir-obj_name ls_tadir-devclass.` )
      ( `    INSERT ls_tadir INTO TABLE lt_tadir.` )
      ( `  ENDLOOP.` )
      ( `  IF iv_trkorr IS NOT INITIAL.` )
      ( `    ls_checks-transport-required  = abap_true.` )
      ( `    ls_checks-transport-transport = iv_trkorr.` )
      ( `  ENDIF.` )
      ( `  CREATE OBJECT li_log TYPE zcl_abapgit_log.` )
      ( `  TRY.` )
      ( `      zcl_abapgit_objects=>delete( it_tadir = lt_tadir is_checks = ls_checks ii_log = li_log ).` )
      ( `      COMMIT WORK.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `  lt_messages = li_log->get_messages( ).` )
      ( `  LOOP AT lt_messages INTO ls_message WHERE type CA 'EWA'.` )
      ( `    CONCATENATE ls_message-type ls_message-obj_type ls_message-obj_name ls_message-text` )
      ( `      INTO lv_line SEPARATED BY space.` )
      ( `    APPEND lv_line TO ct_messages.` )
      ( `  ENDLOOP.` )
      ( `ENDFORM.` )
      ( `FORM repo_changes USING iv_package TYPE devclass iv_user TYPE string iv_token TYPE string` )
      ( `                 CHANGING cv_count TYPE i cv_i18n TYPE i cv_error TYPE string.` )
      ( `  DATA li_repo    TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA lt_results TYPE zif_abapgit_definitions=>ty_results_tt.` )
      ( `  DATA ls_result  TYPE zif_abapgit_definitions=>ty_result.` )
      ( `  DATA lx_error   TYPE REF TO zcx_abapgit_exception.` )
      ( `  CLEAR: cv_count, cv_i18n.` )
      ( `  PERFORM get_repo USING iv_package iv_user iv_token CHANGING li_repo cv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  TRY.` )
      ( `      li_repo->refresh( iv_drop_cache = abap_true ).` )
      ( `      lt_results = zcl_abapgit_repo_status=>calculate( li_repo ).` )
      " lstate D: deleted in the system while the repository stayed registered (e.g. an uninstall
      " that kept authorization objects for roles) - GitHub did not change, the pull restores it
      ( `      LOOP AT lt_results INTO ls_result WHERE rstate IS NOT INITIAL OR lstate = 'D'.` )
      ( `        IF ls_result-filename CP '*.i18n.*'.` )
      ( `          cv_i18n = cv_i18n + 1.` )
      ( `        ELSE.` )
      ( `          cv_count = cv_count + 1.` )
      ( `        ENDIF.` )
      ( `      ENDLOOP.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `ENDFORM.` )
      " parent of a subpackage from the remote folders (folder logic FULL: folder = package name,
      " the start folder /src/ = the repository package)
      ( `FORM repo_package_parent USING iv_package TYPE devclass iv_sub TYPE devclass iv_user TYPE string` )
      ( `                               iv_token TYPE string CHANGING cv_parent TYPE devclass.` )
      ( `  DATA li_repo  TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA lv_error TYPE string.` )
      ( `  DATA lt_parts TYPE string_table.` )
      ( `  DATA lv_count TYPE i.` )
      ( `  DATA lv_last  TYPE string.` )
      ( `  DATA lv_prev  TYPE string.` )
      ( `  DATA lv_sub   TYPE string.` )
      ( `  CLEAR cv_parent.` )
      ( `  PERFORM get_repo USING iv_package iv_user iv_token CHANGING li_repo lv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  lv_sub = to_lower( iv_sub ).` )
      ( `  TRY.` )
      ( `      DATA(lt_files) = li_repo->get_files_remote( ).` )
      ( `    CATCH zcx_abapgit_exception.` )
      ( `      RETURN.` )
      ( `  ENDTRY.` )
      ( `  LOOP AT lt_files ASSIGNING FIELD-SYMBOL(<ls_file>) WHERE filename = 'package.devc.xml'.` )
      ( `    SPLIT <ls_file>-path AT '/' INTO TABLE lt_parts.` )
      ( `    DELETE lt_parts WHERE table_line IS INITIAL.` )
      ( `    lv_count = lines( lt_parts ).` )
      ( `    IF lv_count < 2.` )
      ( `      CONTINUE.` )
      ( `    ENDIF.` )
      ( `    READ TABLE lt_parts INDEX lv_count INTO lv_last.` )
      ( `    IF lv_last <> lv_sub.` )
      ( `      CONTINUE.` )
      ( `    ENDIF.` )
      ( `    READ TABLE lt_parts INDEX lv_count - 1 INTO lv_prev.` )
      ( `    IF lv_count = 2.` )
      ( `      cv_parent = iv_package.` )
      ( `    ELSE.` )
      ( `      cv_parent = to_upper( lv_prev ).` )
      ( `    ENDIF.` )
      ( `    RETURN.` )
      ( `  ENDLOOP.` )
      ( `ENDFORM.` )
      ( `FORM repo_pull USING iv_package TYPE devclass iv_trkorr TYPE trkorr iv_user TYPE string iv_token TYPE string` )
      ( `              CHANGING ct_messages TYPE string_table cv_status TYPE sy-msgty cv_error TYPE string.` )
      ( `  DATA li_repo     TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA li_pull     TYPE REF TO zif_abapgit_repo_pull.` )
      ( `  DATA ls_checks   TYPE zif_abapgit_definitions=>ty_deserialize_checks.` )
      ( `  DATA li_log      TYPE REF TO zif_abapgit_log.` )
      ( `  DATA lt_messages TYPE zif_abapgit_log=>ty_log_outs.` )
      ( `  DATA ls_message  TYPE zif_abapgit_log=>ty_log_out.` )
      ( `  DATA lo_settings TYPE REF TO zcl_abapgit_settings.` )
      ( `  DATA lv_popup    TYPE abap_bool.` )
      ( `  DATA lv_line     TYPE string.` )
      ( `  DATA lx_error    TYPE REF TO zcx_abapgit_exception.` )
      ( `  FIELD-SYMBOLS <ls_item> TYPE zif_abapgit_definitions=>ty_overwrite.` )
      ( `  PERFORM get_repo USING iv_package iv_user iv_token CHANGING li_repo cv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  TRY.` )
      ( `      li_repo->refresh( iv_drop_cache = abap_true ).` )
      ( `      li_pull = zcl_abapgit_repo_factory=>get_repo_pull( li_repo ).` )
      ( `      ls_checks = li_pull->checks( ).` )
      ( `      LOOP AT ls_checks-overwrite ASSIGNING <ls_item>.` )
      ( `        <ls_item>-decision = zif_abapgit_definitions=>c_yes.` )
      ( `      ENDLOOP.` )
      ( `      LOOP AT ls_checks-warning_package ASSIGNING <ls_item>.` )
      ( `        <ls_item>-decision = zif_abapgit_definitions=>c_yes.` )
      ( `      ENDLOOP.` )
      ( `      LOOP AT ls_checks-data_loss ASSIGNING <ls_item>.` )
      ( `        <ls_item>-decision = zif_abapgit_definitions=>c_no.` )
      ( `        CONCATENATE 'W' <ls_item>-obj_type <ls_item>-obj_name 'skipped: data loss' INTO lv_line SEPARATED BY space.` )
      ( `        APPEND lv_line TO ct_messages.` )
      ( `      ENDLOOP.` )
      ( `      LOOP AT ls_checks-delete_tabl_with_data ASSIGNING <ls_item>.` )
      ( `        <ls_item>-decision = zif_abapgit_definitions=>c_no.` )
      ( `        CONCATENATE 'W' <ls_item>-obj_type <ls_item>-obj_name 'not deleted: table has data' INTO lv_line SEPARATED BY space.` )
      ( `        APPEND lv_line TO ct_messages.` )
      ( `      ENDLOOP.` )
      ( `      ls_checks-requirements-decision = zif_abapgit_definitions=>c_yes.` )
      ( `      ls_checks-dependencies-decision = zif_abapgit_definitions=>c_yes.` )
      ( `      IF ls_checks-transport-required = abap_true AND iv_trkorr IS INITIAL.` )
      ( `        cv_error = 'The packages record changes: enter a request (P_TRKORR)'.` )
      ( `        RETURN.` )
      ( `      ENDIF.` )
      " abapGit asks for a request only when the root package of the repository records changes;
      " subpackages that record (Standard ABAP in HOME) need it as well - given request always
      ( `      IF iv_trkorr IS NOT INITIAL.` )
      ( `        ls_checks-transport-required  = abap_true.` )
      ( `        ls_checks-transport-transport = iv_trkorr.` )
      ( `      ENDIF.` )
      ( `      IF ls_checks-customizing-required = abap_true.` )
      ( `        ls_checks-customizing-transport = iv_trkorr.` )
      ( `      ENDIF.` )
      ( `      lo_settings = zcl_abapgit_persist_factory=>get_settings( )->read( ).` )
      ( `      lv_popup = lo_settings->get_activate_wo_popup( ).` )
      ( `      lo_settings->set_activate_wo_popup( abap_true ).` )
      ( `      CREATE OBJECT li_log TYPE zcl_abapgit_log.` )
      ( `      li_pull->pull( is_checks = ls_checks ii_log = li_log ).` )
      ( `      COMMIT WORK.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `  IF lo_settings IS BOUND.` )
      ( `    lo_settings->set_activate_wo_popup( lv_popup ).` )
      ( `  ENDIF.` )
      ( `  " the abapGit log also after an exception: it names the objects that failed` )
      ( `  IF li_log IS BOUND.` )
      ( `    cv_status = li_log->get_status( ).` )
      ( `    lt_messages = li_log->get_messages( ).` )
      ( `    LOOP AT lt_messages INTO ls_message WHERE type CA 'EWA'.` )
      ( `      CONCATENATE ls_message-type ls_message-obj_type ls_message-obj_name ls_message-text` )
      ( `        INTO lv_line SEPARATED BY space.` )
      ( `      APPEND lv_line TO ct_messages.` )
      ( `    ENDLOOP.` )
      ( `  ENDIF.` )
      ( `ENDFORM.` )
      ( `FORM repo_purge USING iv_package TYPE devclass iv_trkorr TYPE trkorr` )
      ( `               CHANGING ct_messages TYPE string_table cv_error TYPE string.` )
      ( `  DATA li_repo     TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA ls_checks   TYPE zif_abapgit_definitions=>ty_delete_checks.` )
      ( `  DATA li_log      TYPE REF TO zif_abapgit_log.` )
      ( `  DATA lt_messages TYPE zif_abapgit_log=>ty_log_outs.` )
      ( `  DATA ls_message  TYPE zif_abapgit_log=>ty_log_out.` )
      ( `  DATA lv_line     TYPE string.` )
      ( `  DATA lv_empty    TYPE string.` )
      ( `  DATA lx_error    TYPE REF TO zcx_abapgit_exception.` )
      ( `  PERFORM get_repo USING iv_package lv_empty lv_empty CHANGING li_repo cv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  IF iv_trkorr IS NOT INITIAL.` )
      ( `    ls_checks-transport-required  = abap_true.` )
      ( `    ls_checks-transport-transport = iv_trkorr.` )
      ( `  ENDIF.` )
      ( `  TRY.` )
      ( `      li_log = zcl_abapgit_repo_srv=>get_instance( )->purge( ii_repo = li_repo is_checks = ls_checks` )
      ( `                                                             iv_keep_repo = abap_false ).` )
      ( `      COMMIT WORK.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `  IF li_log IS BOUND.` )
      ( `    lt_messages = li_log->get_messages( ).` )
      ( `    LOOP AT lt_messages INTO ls_message WHERE type CA 'EWA'.` )
      ( `      CONCATENATE ls_message-type ls_message-obj_type ls_message-obj_name ls_message-text` )
      ( `        INTO lv_line SEPARATED BY space.` )
      ( `      APPEND lv_line TO ct_messages.` )
      ( `    ENDLOOP.` )
      ( `  ENDIF.` )
      ( `ENDFORM.` )
      ( `FORM repo_exclude_remote USING iv_package TYPE devclass iv_user TYPE string iv_token TYPE string` )
      ( `                               iv_release TYPE i iv_apply TYPE abap_bool` )
      ( `                         CHANGING ct_missing TYPE string_table cv_error TYPE string.` )
      ( `  DATA li_repo     TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA lt_files    TYPE zif_abapgit_git_definitions=>ty_files_tt.` )
      ( `  DATA ls_file     TYPE zif_abapgit_git_definitions=>ty_file.` )
      ( `  DATA ls_settings TYPE zif_abapgit_persistence=>ty_repo-local_settings.` )
      ( `  DATA lt_parts    TYPE string_table.` )
      ( `  DATA lv_part     TYPE string.` )
      ( `  DATA lv_path     TYPE string.` )
      ( `  DATA lv_pattern  TYPE string.` )
      ( `  DATA lv_len      TYPE i.` )
      ( `  DATA lv_off      TYPE i.` )
      ( `  DATA lv_year     TYPE string.` )
      ( `  DATA lv_sep      TYPE string.` )
      ( `  DATA lv_need     TYPE i.` )
      ( `  DATA lx_error    TYPE REF TO zcx_abapgit_exception.` )
      ( `  CLEAR ct_missing.` )
      ( `  PERFORM get_repo USING iv_package iv_user iv_token CHANGING li_repo cv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  TRY.` )
      ( `      lt_files = li_repo->get_files_remote( ).` )
      ( `      ls_settings = li_repo->get_local_settings( ).` )
      ( `      LOOP AT lt_files INTO ls_file.` )
      ( `        SPLIT ls_file-path AT '/' INTO TABLE lt_parts.` )
      ( `        CLEAR lv_path.` )
      ( `        LOOP AT lt_parts INTO lv_part.` )
      ( `          IF lv_part IS INITIAL.` )
      ( `            CONTINUE.` )
      ( `          ENDIF.` )
      ( `          CONCATENATE lv_path '/' lv_part INTO lv_path.` )
      ( `          lv_len = strlen( lv_part ).` )
      ( `          IF lv_len <= 5.` )
      ( `            CONTINUE.` )
      ( `          ENDIF.` )
      ( `          lv_off = lv_len - 4.` )
      ( `          lv_year = lv_part+lv_off(4).` )
      ( `          lv_off = lv_len - 5.` )
      ( `          lv_sep = lv_part+lv_off(1).` )
      ( `          IF lv_sep <> '_' OR lv_year CN '0123456789'.` )
      ( `            CONTINUE.` )
      ( `          ENDIF.` )
      ( `          CASE lv_year.` )
      ( `            WHEN '2020'. lv_need = 755.` )
      ( `            WHEN '2021'. lv_need = 756.` )
      ( `            WHEN '2022'. lv_need = 757.` )
      ( `            WHEN '2023'. lv_need = 758.` )
      ( `            WHEN OTHERS. lv_need = 816.` )
      ( `          ENDCASE.` )
      ( `          IF lv_need > iv_release.` )
      ( `            CONCATENATE lv_path '/*' INTO lv_pattern.` )
      ( `            READ TABLE ls_settings-exclude_remote_paths WITH KEY table_line = lv_pattern TRANSPORTING NO FIELDS.` )
      ( `            IF sy-subrc <> 0.` )
      ( `              APPEND lv_pattern TO ls_settings-exclude_remote_paths.` )
      ( `              APPEND lv_pattern TO ct_missing.` )
      ( `            ENDIF.` )
      ( `            EXIT.` )
      ( `          ENDIF.` )
      ( `        ENDLOOP.` )
      ( `      ENDLOOP.` )
      ( `      IF iv_apply = abap_true AND ct_missing IS NOT INITIAL.` )
      ( `        li_repo->set_local_settings( ls_settings ).` )
      ( `        COMMIT WORK.` )
      ( `      ENDIF.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `ENDFORM.` )
      " names of the objects in the remote repository (file name = object name, '#' for '/')
      ( `FORM repo_object_names USING iv_package TYPE devclass iv_user TYPE string iv_token TYPE string` )
      ( `                       CHANGING ct_names TYPE string_table.` )
      ( `  DATA li_repo  TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA lv_error TYPE string.` )
      ( `  DATA lv_name  TYPE string.` )
      ( `  DATA lv_rest  TYPE string.` )
      ( `  PERFORM get_repo USING iv_package iv_user iv_token CHANGING li_repo lv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  TRY.` )
      ( `      DATA(lt_files) = li_repo->get_files_remote( ).` )
      ( `    CATCH zcx_abapgit_exception.` )
      ( `      RETURN.` )
      ( `  ENDTRY.` )
      ( `  LOOP AT lt_files ASSIGNING FIELD-SYMBOL(<ls_file>) WHERE filename CP '*.*'.` )
      ( `    SPLIT <ls_file>-filename AT '.' INTO lv_name lv_rest.` )
      ( `    IF lv_name IS INITIAL OR lv_name = 'package'.` )
      ( `      CONTINUE.` )
      ( `    ENDIF.` )
      ( `    TRANSLATE lv_name USING '#/'.` )
      ( `    lv_name = to_upper( lv_name ).` )
      ( `    READ TABLE ct_names TRANSPORTING NO FIELDS WITH KEY table_line = lv_name.` )
      ( `    IF sy-subrc <> 0.` )
      ( `      APPEND lv_name TO ct_names.` )
      ( `    ENDIF.` )
      ( `  ENDLOOP.` )
      ( `ENDFORM.` )
      ( `FORM repo_delete USING iv_package TYPE devclass CHANGING cv_error TYPE string.` )
      ( `  DATA li_repo  TYPE REF TO zif_abapgit_repo.` )
      ( `  DATA lv_empty TYPE string.` )
      ( `  DATA lx_error TYPE REF TO zcx_abapgit_exception.` )
      ( `  PERFORM get_repo USING iv_package lv_empty lv_empty CHANGING li_repo cv_error.` )
      ( `  IF li_repo IS NOT BOUND.` )
      ( `    RETURN.` )
      ( `  ENDIF.` )
      ( `  TRY.` )
      ( `      zcl_abapgit_repo_srv=>get_instance( )->delete( li_repo ).` )
      ( `      COMMIT WORK.` )
      ( `    CATCH zcx_abapgit_exception INTO lx_error.` )
      ( `      cv_error = lx_error->get_text( ).` )
      ( `  ENDTRY.` )
      ( `ENDFORM.` ) ).

    GENERATE SUBROUTINE POOL lt_code NAME mv_pool MESSAGE lv_message LINE lv_line.
    IF sy-subrc <> 0.
      mv_pool_error = |abapGit API not usable (generated line { lv_line }): { lv_message }|.
      CLEAR mv_pool.
    ENDIF.
    r = mv_pool.
  ENDMETHOD.


  METHOD find_repositories.
    " Prio 2 - one step per repository in catalog order; a step waits while a step it depends on
    " has an open action or an error (tools are decoupled: nothing waits for them)
    DATA lt_open TYPE string_table.

    CHECK repo_selected( ) = abap_true.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      add( i_prio = 2 i_kind = c_install i_category = 'REPO_ERROR' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = mv_pool_error ).
      RETURN.
    ENDIF.
    git_credentials( IMPORTING e_user = DATA(lv_user) e_token = DATA(lv_token) ).

    LOOP AT repo_catalog( ) INTO DATA(ls_repo) WHERE selected = abap_true.
      DATA(lv_name) = CONV sobj_name( ls_repo-package ).
      DATA(lv_waits_for) = ``.
      LOOP AT ls_repo-depends INTO DATA(lv_depends).
        IF line_exists( lt_open[ table_line = lv_depends ] ).
          lv_waits_for = |{ lv_waits_for }{ COND string( WHEN lv_waits_for IS NOT INITIAL THEN `, ` ) }{ lv_depends }|.
        ENDIF.
      ENDLOOP.
      IF lv_waits_for IS NOT INITIAL.
        add( i_prio = 2 i_kind = c_install i_category = 'REPO_WAITING' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name } waits for { lv_waits_for }: install that first, then run again| ).
        APPEND ls_repo-name TO lt_open.
        CONTINUE.
      ENDIF.

      DATA(lv_found)  = abap_false.
      DATA(lv_url)    = ``.
      DATA(lv_branch) = ``.
      DATA(lv_error)  = ``.
      PERFORM repo_info IN PROGRAM (lv_pool) USING ls_repo-package
                                             CHANGING lv_found lv_url lv_branch lv_error.
      IF lv_error IS NOT INITIAL.
        add( i_prio = 2 i_kind = c_install i_category = 'REPO_ERROR' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: { lv_error }| ).
        APPEND ls_repo-name TO lt_open.
        CONTINUE.
      ENDIF.
      IF lv_found = abap_false.
        add( i_prio = 2 i_kind = c_install i_category = 'REPO_MISSING' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: no abapGit repository for { ls_repo-package } ({ ls_repo-url })|
             i_action = 'Register repository' ).
        APPEND ls_repo-name TO lt_open.
        CONTINUE.
      ENDIF.
      IF to_lower( lv_url ) NS to_lower( ls_repo-url ).
        add( i_prio = 2 i_kind = c_install i_category = 'REPO_URL' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name } is connected to { lv_url } ({ lv_branch }), expected { ls_repo-url }| ).
      ENDIF.

      " packages for a newer release: exclude their folders locally before anything is pulled
      DATA(lt_release) = release_packages( ls_repo-package ).
      IF lt_release IS NOT INITIAL.
        DATA(lt_missing) = VALUE string_table( ).
        PERFORM repo_exclude IN PROGRAM (lv_pool) USING ls_repo-package lt_release abap_false
                                                  CHANGING lt_missing lv_error.
        IF lv_error IS NOT INITIAL.
          add( i_prio = 2 i_kind = c_install i_category = 'REPO_ERROR' i_object = 'DEVC' i_name = lv_name
               i_info = |{ ls_repo-name }: { lv_error }| ).
          APPEND ls_repo-name TO lt_open.
          CONTINUE.
        ENDIF.
        IF lt_missing IS NOT INITIAL.
          add( i_prio = 2 i_kind = c_install i_category = 'REPO_RELEASE' i_object = 'DEVC' i_name = lv_name
               i_info = |{ ls_repo-name }: { concat_lines_of( table = lt_release sep = `, ` ) } need(s) a newer | &&
                        |release than SAP_BASIS { system_release( ) } - exclude { concat_lines_of( table = lt_missing sep = `, ` ) }|
               i_action = 'Exclude locally (abapGit)' ).
          APPEND ls_repo-name TO lt_open.
          CONTINUE.
        ENDIF.
      ENDIF.

      " one request per pull: all recording packages must fit P_TRKORR (no popup, no dump)
      DATA(lv_mix) = transport_mix( ls_repo-package ).
      IF lv_mix IS NOT INITIAL.
        add( i_prio = 2 i_kind = c_install i_category = 'TRANSPORT_MIX' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: { lv_mix } - no pull; align the transport layer of templates | &&
                      |{ p_tplac }/{ p_tplnac } (PKG_ATTR) or choose another request| ).
        APPEND ls_repo-name TO lt_open.
        CONTINUE.
      ENDIF.

      DATA(lv_count) = 0.
      DATA(lv_i18n)  = 0.
      PERFORM repo_changes IN PROGRAM (lv_pool) USING ls_repo-package lv_user lv_token
                                                CHANGING lv_count lv_i18n lv_error.
      IF lv_error IS NOT INITIAL.
        add( i_prio = 2 i_kind = c_install i_category = 'REPO_ERROR' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: { lv_error }{ COND string( WHEN lv_token IS INITIAL
                                                                THEN ` - private repository? SM59 destination with a ` &&
                                                                     `GitHub token in P_GITDST (F1)` ) }| ).
        APPEND ls_repo-name TO lt_open.
        CONTINUE.
      ENDIF.
      IF lv_count > 0.
        add( i_prio = 2 i_kind = c_install i_category = 'REPO_PULL' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: { lv_count } object(s) differ from GitHub ({ lv_branch })|
             i_action = 'Pull (yes to all)' ).
        APPEND ls_repo-name TO lt_open.
      ENDIF.
      " translation files only (.i18n.*): abapGit cannot import all of them on every release, a pull
      " does not change them - hint, translate in the system if needed (tools: ZPRC_TRANSLATE_DE)
      IF lv_i18n > 0.
        add( i_prio = 2 i_kind = c_install i_category = 'REPO_I18N' i_object = 'DEVC' i_name = lv_name i_ok = abap_true
             i_info = |{ ls_repo-name }: { lv_i18n } translation file(s) differ from GitHub - not importable here, | &&
                      |harmless for the function (texts in the original language)| ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD inactive_objects.
    " inactive objects whose object directory entry is in the installation tree
    " - without packages of a newer release (they cannot be activated here)
    DATA lr_tree TYPE RANGE OF devclass.
    DATA(lt_skip) = release_tree( ).
    lr_tree = VALUE #( FOR lv_pack IN root_tree( ) WHERE ( table_line IS NOT INITIAL )
                       ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    LOOP AT lt_skip INTO DATA(lv_skip).
      DELETE lr_tree WHERE low = lv_skip.
    ENDLOOP.
    CHECK lr_tree IS NOT INITIAL.
    IF i_stale = abap_false.
      SELECT w~* FROM dwinactiv AS w
        INNER JOIN tadir AS t ON t~object = w~object AND t~obj_name = w~obj_name
        WHERE t~pgmid = 'R3TR' AND t~devclass IN @lr_tree
        INTO CORRESPONDING FIELDS OF TABLE @rt.
    ENDIF.

    " sub-objects without an own directory entry (e.g. REPS of a function group or of an
    " include): main object via the standard mapping LIMU -> R3TR (TR_CHECK_TYPE).
    " A source (REPS) without inactive version is a stale worklist entry (seen after abapGit
    " pulls on 2023): activation fails on it, removing it from the worklist is the repair
    DATA lt_sub TYPE tt_inactive.
    SELECT w~* FROM dwinactiv AS w
      WHERE NOT EXISTS ( SELECT obj_name FROM tadir
                           WHERE pgmid = 'R3TR' AND object = w~object AND obj_name = w~obj_name )
      INTO CORRESPONDING FIELDS OF TABLE @lt_sub.
    LOOP AT lt_sub INTO DATA(ls_sub).
      DATA ls_e071 TYPE e071.
      DATA ls_main TYPE tadir.
      CLEAR ls_main.
      ls_e071 = VALUE #( pgmid = 'LIMU' object = ls_sub-object obj_name = ls_sub-obj_name ).
      CALL FUNCTION 'TR_CHECK_TYPE'
        EXPORTING wi_e071  = ls_e071
        IMPORTING we_tadir = ls_main.
      CHECK ls_main-obj_name IS NOT INITIAL.
      SELECT SINGLE devclass FROM tadir
        WHERE pgmid = 'R3TR' AND object = @ls_main-object AND obj_name = @ls_main-obj_name
        INTO @DATA(lv_main_devclass).
      CHECK sy-subrc = 0 AND lv_main_devclass IN lr_tree.
      DATA(lv_stale) = abap_false.
      IF ls_sub-object = 'REPS'.
        SELECT SINGLE @abap_true FROM reposrc
          WHERE progname = @ls_sub-obj_name AND r3state = 'I'
          INTO @DATA(lv_has_inactive).
        lv_stale = xsdbool( sy-subrc <> 0 ).
        CLEAR lv_has_inactive.
      ENDIF.
      IF lv_stale = i_stale.
        APPEND ls_sub TO rt.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_inactive.
    " content of packages for a newer release (pulled before the exclusion, or by hand): one row
    " per release package, deleted together so that abapGit can sort the dependencies
    LOOP AT release_packages( p_all ) INTO DATA(lv_release).
      DATA(lt_content) = release_content( CONV #( lv_release ) ).
      CHECK lt_content IS NOT INITIAL.
      DATA(lv_names) = ``.
      LOOP AT lt_content INTO DATA(lv_entry) TO 6.
        SPLIT lv_entry AT '|' INTO DATA(lv_type) DATA(lv_obj) DATA(lv_dummy).
        lv_names = |{ lv_names } { lv_type } { lv_obj }|.
      ENDLOOP.
      add( i_prio = 2 i_kind = c_install i_category = 'RELEASE_OBJ' i_object = 'DEVC'
           i_name = CONV #( lv_release ) i_devclass = CONV #( lv_release )
           i_info = |{ lines( lt_content ) } object(s) for SAP_BASIS { required_release( CONV #( lv_release ) ) }| &&
                    | or higher (system { system_release( ) }):{ lv_names }| &&
                    COND string( WHEN lines( lt_content ) > 6 THEN ` ...` )
           i_action = 'Delete content (abapGit)' ).
    ENDLOOP.

    " stale worklist entries first: they are no inactive objects, but every activation stops on them
    LOOP AT inactive_objects( i_stale = abap_true ) INTO DATA(ls_stale).
      add( i_prio = 2 i_kind = c_install i_category = 'WORKLIST' i_object = ls_stale-object
           i_name = CONV #( ls_stale-obj_name )
           i_info = `In the inactive worklist, but there is no inactive version: every mass activation stumbles over it`
           i_action = 'Remove from worklist' ).
    ENDLOOP.

    DATA(lt_inactive) = inactive_objects( ).
    CHECK lt_inactive IS NOT INITIAL.
    DATA(lv_list) = ``.
    LOOP AT lt_inactive INTO DATA(ls_object) TO 5.
      lv_list = |{ lv_list } { ls_object-object } { ls_object-obj_name }|.
    ENDLOOP.
    add( i_prio = 2 i_kind = c_install i_category = 'INACTIVE' i_object = 'DEVC' i_name = CONV #( p_all )
         i_info = |{ lines( lt_inactive ) } inactive object(s) below the root:{ lv_list }|
               && COND string( WHEN lines( lt_inactive ) > 5 THEN ` ...` )
         i_action = 'Activate (mass, loop)' ).
  ENDMETHOD.


  METHOD register_repo.
    DATA(lt_catalog) = repo_catalog( ).
    READ TABLE lt_catalog INTO DATA(ls_repo) WITH KEY package = CONV devclass( i_name ).
    IF sy-subrc <> 0.
      r = fail( `ERROR: not in the repository catalog` ).
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Register { ls_repo-url } for { ls_repo-package } (branch main, folder logic FULL, language version any)|.
      RETURN.
    ENDIF.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    git_credentials( IMPORTING e_user = DATA(lv_user) e_token = DATA(lv_token) ).
    DATA(lv_error) = ``.
    PERFORM repo_register IN PROGRAM (lv_pool) USING ls_repo-package ls_repo-url lv_user lv_token
                                               CHANGING lv_error.
    r = COND #( WHEN lv_error IS INITIAL THEN `Registered in abapGit` ELSE fail( |ERROR: { lv_error }| ) ).
  ENDMETHOD.


  METHOD pull_repo.
    DATA lt_messages TYPE string_table.
    DATA lv_status   TYPE sy-msgty.

    DATA(lt_catalog) = repo_catalog( ).
    READ TABLE lt_catalog INTO DATA(ls_repo) WITH KEY package = CONV devclass( i_name ).
    IF sy-subrc <> 0.
      r = fail( `ERROR: not in the repository catalog` ).
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Pull { ls_repo-name }: overwrite yes, data loss no, activation without popup|
       && COND string( WHEN p_trkorr IS NOT INITIAL THEN |, request { p_trkorr }| ).
      RETURN.
    ENDIF.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    git_credentials( IMPORTING e_user = DATA(lv_user) e_token = DATA(lv_token) ).
    DATA(lv_error) = ``.
    PERFORM repo_pull IN PROGRAM (lv_pool) USING ls_repo-package p_trkorr lv_user lv_token
                                           CHANGING lt_messages lv_status lv_error.

    " every warning and error of the pull as its own row (once): material to improve the kit.
    " Known harmless: abapGit cannot import translations of package texts (name > 30 characters
    " in the translation key) - one summary row
    DATA lt_seen TYPE string_table.
    DATA(lv_harmless) = 0.
    DATA(lv_errors)   = 0.
    " objects abapGit could not import because their package records no changes: abapGit reports
    " two errors per object ("Change recording must be activated for package X", "Import of object
    " ... failed") - one row per package instead, the kit sets the recording (PKG_RECORD) and pulls
    " again; what still fails then shows up in the next pull's log
    TYPES: BEGIN OF ty_rec,
             package TYPE string,
             count   TYPE i,
           END OF ty_rec.
    DATA lt_rec        TYPE SORTED TABLE OF ty_rec WITH UNIQUE KEY package.
    DATA lt_rec_prefix TYPE SORTED TABLE OF string WITH UNIQUE KEY table_line.
    LOOP AT lt_messages INTO DATA(lv_rec_msg).
      " (?-x): ABAP runs PCRE in extended mode, blanks in the pattern would be ignored
      FIND PCRE `(?-x)^(.*)Change recording must be activated for package (\S+)` IN lv_rec_msg
           SUBMATCHES DATA(lv_rec_prefix) DATA(lv_rec_pkg).
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      INSERT lv_rec_prefix INTO TABLE lt_rec_prefix.
      READ TABLE lt_rec ASSIGNING FIELD-SYMBOL(<ls_rec>) WITH TABLE KEY package = lv_rec_pkg.
      IF sy-subrc <> 0.
        INSERT VALUE #( package = lv_rec_pkg ) INTO TABLE lt_rec ASSIGNING <ls_rec>.
      ENDIF.
      <ls_rec>-count += 1.
      IF NOT line_exists( mt_record_pkgs[ table_line = |{ lv_rec_pkg }\|{ ls_repo-package }| ] ).
        APPEND |{ lv_rec_pkg }\|{ ls_repo-package }| TO mt_record_pkgs.
      ENDIF.
    ENDLOOP.
    LOOP AT lt_messages INTO DATA(lv_message).
      IF lv_message CS 'exceeds ABAP 30-characters' OR lv_message CS 'Import of translations for'.
        lv_harmless += 1.
        CONTINUE.
      ENDIF.
      IF lv_message CP 'E *' OR lv_message CP 'A *'.
        lv_errors += 1.
      ENDIF.
      IF lt_rec_prefix IS NOT INITIAL.
        FIND PCRE `(?-x)^(.*)(Change recording must be activated|Import of object .* failed)` IN lv_message
             SUBMATCHES DATA(lv_msg_prefix).
        IF sy-subrc = 0 AND line_exists( lt_rec_prefix[ table_line = lv_msg_prefix ] ).
          CONTINUE.   " in the row per package below
        ENDIF.
      ENDIF.
      CHECK NOT line_exists( lt_seen[ table_line = lv_message ] ).
      APPEND lv_message TO lt_seen.
    ENDLOOP.
    add_log( i_prio = 2 i_kind = c_install i_category = 'PULL_LOG' i_name = i_name it_lines = lt_seen ).
    IF lv_harmless > 0.
      add( i_prio = 2 i_kind = c_install i_category = 'PULL_LOG' i_object = 'DEVC' i_name = i_name
           i_info = |{ lv_harmless } message(s) on translations of package texts ignored (known abapGit limit, harmless)| ).
    ENDIF.
    LOOP AT lt_rec INTO DATA(ls_rec).
      add( i_prio = 2 i_kind = c_install i_category = 'PULL_LOG' i_object = 'DEVC' i_name = i_name
           i_info = |Package { ls_rec-package } records no changes: { ls_rec-count } object(s) not imported - | &&
                    |the kit sets the recording (PKG_RECORD) and pulls again| ).
    ENDLOOP.
    r = COND #( WHEN lv_error IS NOT INITIAL THEN fail( |ERROR: { lv_error }| )
                WHEN lv_status = 'E' AND lv_errors > 0
                                             THEN fail( |ERROR: pulled with errors ({ lv_errors } error(s), see PULL_LOG)| )
                WHEN lv_status = 'E'         THEN |Pulled (only known harmless translation messages)|
                ELSE |Pulled (status { lv_status }, { lines( lt_messages ) } warning(s), see PULL_LOG)| ).
  ENDMETHOD.


  METHOD exclude_release.
    " local abapGit setting exclude_remote_paths: the folders of packages for a newer release are
    " neither pulled nor treated as local objects to delete (the repository stays unchanged)
    DATA lt_missing TYPE string_table.
    DATA(lt_release) = release_packages( CONV #( i_name ) ).
    IF lt_release IS INITIAL.
      r = `Nothing to exclude`.
      RETURN.
    ENDIF.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    DATA(lv_error)   = ``.
    DATA(lv_package) = CONV devclass( i_name ).
    DATA(lv_apply)   = xsdbool( i_test = abap_false ).
    PERFORM repo_exclude IN PROGRAM (lv_pool) USING lv_package lt_release lv_apply
                                              CHANGING lt_missing lv_error.
    r = COND #( WHEN lv_error IS NOT INITIAL THEN fail( |ERROR: { lv_error }| )
                WHEN i_test = abap_true      THEN |Exclude { concat_lines_of( table = lt_missing sep = `, ` ) }|
                ELSE |Excluded { concat_lines_of( table = lt_missing sep = `, ` ) }| ).
  ENDMETHOD.


  METHOD exclude_release_remote.
    " before the first pull the packages for a newer release do not exist locally: the folders
    " are found in the remote file list (name suffix _YYYY) and excluded in the local abapGit
    " settings (not transported, the repository is unchanged)
    DATA lt_missing TYPE string_table.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    git_credentials( IMPORTING e_user = DATA(lv_user) e_token = DATA(lv_token) ).
    DATA(lv_package) = CONV devclass( i_name ).
    DATA(lv_release) = system_release( ).
    DATA(lv_apply)   = xsdbool( i_test = abap_false ).
    DATA(lv_error)   = ``.
    PERFORM repo_exclude_remote IN PROGRAM (lv_pool) USING lv_package lv_user lv_token lv_release lv_apply
                                                    CHANGING lt_missing lv_error.
    r = COND #( WHEN lv_error IS NOT INITIAL THEN fail( |ERROR: { lv_error }| )
                WHEN lt_missing IS INITIAL   THEN `Nothing to exclude (remote)`
                ELSE |Excluded before the first pull: { concat_lines_of( table = lt_missing sep = `, ` ) }| ).
  ENDMETHOD.


  METHOD release_content.
    " all objects (except packages) in the package and its subpackages: "TYPE|NAME|PACKAGE".
    " Deletion flag set = already deleted in an open request (TADIR goes with the release)
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_pack IN subtree( i_package ) ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    SELECT object, obj_name, devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_tree AND delflag = @space
      ORDER BY object, obj_name
      INTO TABLE @DATA(lt_tadir).
    rt = VALUE #( FOR ls_tadir IN lt_tadir ( |{ ls_tadir-object }\|{ ls_tadir-obj_name }\|{ ls_tadir-devclass }| ) ).
  ENDMETHOD.


  METHOD delete_release_content.
    " objects for a newer release cannot work here (syntax of that release): delete them with the
    " abapGit API - it sorts the dependencies (projection before BO, BDEF before class, DDLS order)
    " and deletes active and inactive versions; the package stays (folder excluded locally)
    DATA lt_messages TYPE string_table.
    DATA(lt_content) = release_content( CONV #( i_name ) ).
    IF lt_content IS INITIAL.
      r = `Nothing to delete`.
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Delete { lines( lt_content ) } object(s) via abapGit{ COND string( WHEN p_trkorr IS NOT INITIAL
                                                                         THEN |, request { p_trkorr }| ) }|.
      RETURN.
    ENDIF.
    DATA(lv_pool) = git_pool( ).
    IF lv_pool IS INITIAL.
      r = fail( |ERROR: { mv_pool_error }| ).
      RETURN.
    ENDIF.
    DATA(lv_error) = ``.
    " abapGit may remove an object and fail afterwards (BDEF on 758: "... does not exist"), and an
    " object may only go once another one is gone (behavior pool after its BDEF): drop directory
    " entries without object and repeat with the rest while the number decreases (max. 3 passes)
    DATA(lv_ghosts) = 0.
    DATA(lv_pass)   = 0.
    WHILE lt_content IS NOT INITIAL AND lv_pass < 3.
      lv_pass += 1.
      DATA(lv_before) = lines( lt_content ).
      CLEAR lv_error.
      PERFORM objects_delete IN PROGRAM (lv_pool) USING lt_content p_trkorr
                                                  CHANGING lt_messages lv_error.
      lv_ghosts += remove_ghosts( CONV #( i_name ) ).
      lt_content = release_content( CONV #( i_name ) ).
      IF lines( lt_content ) >= lv_before.
        EXIT.   " no progress
      ENDIF.
    ENDWHILE.

    SORT lt_messages.
    DELETE ADJACENT DUPLICATES FROM lt_messages.
    DATA(lv_left) = lines( release_content( CONV #( i_name ) ) ).
    " when nothing is left, every abapGit message is about an object that is gone anyway: API
    " release states (APIS) go with their object ("Object id ... does not exist"), DDLX/SRVB fail in
    " the first pass and go in the next - one summary row instead of two per object
    " - the same when only authorization objects that roles still use are left (UNINST_AUTH_KEPT)
    DATA lt_kept TYPE string_table.
    IF lv_left > 0.
      auth_in_use( EXPORTING i_package = CONV #( i_name ) IMPORTING et_objects = lt_kept ).
    ENDIF.
    IF lv_left <= lines( lt_kept ) AND lt_messages IS NOT INITIAL.
      add( i_prio = 2 i_kind = c_install i_category = 'PULL_LOG' i_object = 'DEVC' i_name = i_name
           i_info = |{ lines( lt_messages ) } abapGit message(s) on objects deleted in a later pass | &&
                    |or with their parent object ignored (harmless: nothing left| &&
                    |{ COND string( WHEN lv_left > 0
                                    THEN | but { lv_left } authorization object(s) kept for roles| ) })| ).
    ELSE.
      add_log( i_prio = 2 i_kind = c_install i_category = 'PULL_LOG' i_name = i_name it_lines = lt_messages ).
    ENDIF.
    " decisive is what is left, not abapGit's message about an object that is gone anyway
    r = COND #( WHEN lv_left > 0 THEN fail( |ERROR: { lv_left } object(s) left, { lv_error } (see PULL_LOG)| )
                ELSE |All objects deleted in { lv_pass } pass(es), deletion recorded in | &&
                     |{ COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }| &&
                     COND string( WHEN lv_ghosts > 0 THEN |, { lv_ghosts } left-over directory entr(y/ies) removed| ) ).
  ENDMETHOD.


  METHOD delete_unused_otr.
    " OTR concepts of the package that no object uses (SOTR_USE/SOTR_USEU): whole concept via the
    " OTR API in its master language, recorded in P_TRKORR; a refusal leaves the entry (PULL_LOG)
    DATA lt_concepts TYPE STANDARD TABLE OF sotr_conc WITH EMPTY KEY.
    DATA lt_used     TYPE STANDARD TABLE OF sotr_conc WITH EMPTY KEY.
    DATA lv_langu    TYPE spras.
    " typed like the interface of BTFR_DELETE_SINGLE_TEXT (an inline xsdbool( ) dumps there)
    DATA lv_string   TYPE c LENGTH 1.
    DATA lv_record   TYPE c LENGTH 1.
    DATA lv_now      TYPE c LENGTH 1 VALUE 'X'.
    DATA lv_request  TYPE trkorr.
    lv_string  = i_long.
    lv_request = p_trkorr.
    lv_record  = COND #( WHEN lv_request IS NOT INITIAL THEN 'X' ).
    IF i_long = abap_true.
      SELECT concept FROM sotr_headu WHERE paket = @i_package INTO TABLE @lt_concepts.
      IF lt_concepts IS NOT INITIAL.
        SELECT DISTINCT concept FROM sotr_useu FOR ALL ENTRIES IN @lt_concepts
          WHERE concept = @lt_concepts-table_line INTO TABLE @lt_used.
      ENDIF.
    ELSE.
      SELECT concept FROM sotr_head WHERE paket = @i_package INTO TABLE @lt_concepts.
      IF lt_concepts IS NOT INITIAL.
        SELECT DISTINCT concept FROM sotr_use FOR ALL ENTRIES IN @lt_concepts
          WHERE concept = @lt_concepts-table_line INTO TABLE @lt_used.
      ENDIF.
    ENDIF.
    LOOP AT lt_concepts INTO DATA(lv_concept).
      CHECK NOT line_exists( lt_used[ table_line = lv_concept ] ).
      IF i_long = abap_true.
        SELECT SINGLE crea_lan FROM sotr_headu WHERE concept = @lv_concept INTO @lv_langu.
      ELSE.
        SELECT SINGLE crea_lan FROM sotr_head WHERE concept = @lv_concept INTO @lv_langu.
      ENDIF.
      CALL FUNCTION 'BTFR_DELETE_SINGLE_TEXT'
        EXPORTING
          concept                  = lv_concept
          langu                    = lv_langu
          flag_string              = lv_string
          flag_correction_entry    = lv_record
          corr_num                 = lv_request
          use_korrnum_immediatedly = lv_now
        EXCEPTIONS
          OTHERS                   = 1.
      IF sy-subrc <> 0.
        add( i_prio = 2 i_kind = c_uninst i_category = 'PULL_LOG' i_object = 'DEVC' i_name = CONV #( i_package )
             i_info = |OTR concept { lv_concept } (package { i_package }) not deleted: { sy-msgid } { sy-msgno } | &&
                      |{ sy-msgv1 } { sy-msgv2 }| ).
      ENDIF.
    ENDLOOP.
    COMMIT WORK.
  ENDMETHOD.


  METHOD remove_ghosts.
    " directory entries (TADIR, worklist) in the package tree whose object no longer exists
    DATA(lt_primary) = primary_tables( ).
    LOOP AT release_content( i_package ) INTO DATA(lv_entry).
      SPLIT lv_entry AT '|' INTO DATA(lv_object) DATA(lv_name) DATA(lv_dummy).
      IF lv_object = 'SOTR' OR lv_object = 'SOTU'.
        " OTR texts no object uses any more (e.g. of a deleted exception class): abapGit never
        " deletes them, so the package keeps its SOTR entry - delete them via the OTR API first
        delete_unused_otr( i_package = CONV #( lv_name ) i_long = xsdbool( lv_object = 'SOTU' ) ).
      ENDIF.
      IF lv_object = 'APIS'.
        " API release state: name = object name + type; a ghost when that object is gone
        " (abapGit deletes the object first, then fails on its release state)
        SPLIT condense( lv_name ) AT space INTO DATA(lv_api_name) DATA(lv_api_type).
        SELECT SINGLE @abap_true FROM tadir
          WHERE pgmid = 'R3TR' AND object = @lv_api_type AND obj_name = @lv_api_name AND delflag = @space
          INTO @DATA(lv_api_alive).
        CHECK sy-subrc <> 0.
        CLEAR lv_api_alive.
      ELSE.
        READ TABLE lt_primary INTO DATA(ls_primary) WITH KEY object = CONV trobjtype( lv_object ).
        CHECK sy-subrc = 0.
        CHECK object_exists( i_object = CONV #( lv_object ) i_name = CONV #( lv_name )
                             i_table  = ls_primary-table  i_field = ls_primary-field ) = abap_false.
      ENDIF.
      delete_worklist( i_object = CONV #( lv_object ) i_name = CONV #( lv_name ) i_test = abap_false ).
      " not in an open request: delete the entry via the official API (TR_TADIR_INTERFACE)
      SELECT SINGLE e~trkorr FROM e071 AS e INNER JOIN e070 AS h ON h~trkorr = e~trkorr
        WHERE e~pgmid = 'R3TR' AND e~object = @lv_object AND e~obj_name = @lv_name
          AND h~trstatus IN ('D','L')
        INTO @DATA(lv_open).
      IF sy-subrc <> 0.
        delete_tadir( i_object = CONV #( lv_object ) i_name = CONV #( lv_name ) i_test = abap_false ).
        IF tadir_exists( i_object = CONV #( lv_object ) i_name = CONV #( lv_name ) ) = abap_false.
          r += 1.     " checked, not just sy-subrc
          CONTINUE.
        ENDIF.
      ENDIF.
      " in an open request TR_TADIR_INTERFACE refuses ("object is locked") and ignores IV_DELFLAG;
      " a release state whose object is gone is refused as well. There is no API for this: only
      " within a critical repair with go the entry is changed directly, the way CTS does it -
      " deletion flag (the request carries the deletion), release state entry removed
      CHECK mv_critical = abap_true.
      IF lv_object = 'APIS'.
        DELETE FROM tadir WHERE pgmid = 'R3TR' AND object = 'APIS' AND obj_name = @lv_name.
      ELSE.
        UPDATE tadir SET delflag = 'X'
          WHERE pgmid = 'R3TR' AND object = @lv_object AND obj_name = @lv_name.
      ENDIF.
      IF sy-subrc = 0.
        r += 1.
      ENDIF.
    ENDLOOP.
    COMMIT WORK.
  ENDMETHOD.


  METHOD record_objects.
    " record objects of recording packages in P_TRKORR when no open request holds them yet
    DATA lv_count TYPE i.
    CHECK p_trkorr IS NOT INITIAL.
    LOOP AT it_objects INTO DATA(ls_object).
      SELECT SINGLE devclass FROM tadir
        WHERE pgmid = 'R3TR' AND object = @ls_object-object AND obj_name = @ls_object-obj_name
        INTO @DATA(lv_devclass).
      CHECK sy-subrc = 0.
      SELECT SINGLE korrflag FROM tdevc WHERE devclass = @lv_devclass INTO @DATA(lv_korrflag).
      CHECK sy-subrc = 0 AND lv_korrflag IS NOT INITIAL.
      SELECT SINGLE e~trkorr FROM e071 AS e INNER JOIN e070 AS h ON h~trkorr = e~trkorr
        WHERE e~pgmid = 'R3TR' AND e~object = @ls_object-object AND e~obj_name = @ls_object-obj_name
          AND h~trstatus IN ('D','L')
        INTO @DATA(lv_open).
      CHECK sy-subrc <> 0.
      CALL FUNCTION 'RS_CORR_INSERT'
        EXPORTING
          object                   = ls_object-obj_name
          object_class             = ls_object-object
          global_lock              = abap_true
          devclass                 = lv_devclass
          korrnum                  = p_trkorr
          use_korrnum_immediatedly = abap_true
          suppress_dialog          = abap_true
        EXCEPTIONS
          OTHERS                   = 1.
      IF sy-subrc = 0.
        lv_count += 1.
      ENDIF.
    ENDLOOP.
    IF lv_count > 0.
      COMMIT WORK.
      r = |{ lv_count } object(s) recorded in { p_trkorr }; |.
    ENDIF.
  ENDMETHOD.


  METHOD activate_inactive.
    " mass activation of everything inactive below the root in up to 5 passes, as long as the
    " number decreases (solves order problems, e.g. CDS views with virtual elements whose class
    " uses CDS types)
    DATA(lt_objects) = inactive_objects( ).
    DATA(lv_before) = lines( lt_objects ).
    IF lv_before = 0.
      " found before an earlier step of this run (e.g. the pull) activated the objects
      r = `Nothing inactive any more (activated by an earlier step of this run)`.
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |{ lv_before } object(s): record in { COND string( WHEN p_trkorr IS INITIAL THEN `-` ELSE CONV string( p_trkorr ) ) }| &&
          |, mass activation in up to 5 passes while the number decreases|.
      RETURN.
    ENDIF.

    " objects of recording packages that are in no open request (e.g. the request of a failed pull
    " was deleted): record them in P_TRKORR, otherwise the activation stops
    DATA(lv_recorded) = record_objects( lt_objects ).

    DATA(lv_count) = lv_before.
    DATA(lv_pass) = 0.
    WHILE lv_count > 0 AND lv_pass < 5.
      lv_pass += 1.
      CALL FUNCTION 'RS_WORKING_OBJECTS_ACTIVATE'
        EXPORTING
          activate_ddic_objects = abap_true
          with_popup            = abap_false
          ui_decoupled          = abap_true
        TABLES
          objects               = lt_objects
        EXCEPTIONS
          OTHERS                = 1.
      COMMIT WORK.
      lt_objects = inactive_objects( ).
      IF lines( lt_objects ) >= lv_count.
        lv_count = lines( lt_objects ).
        EXIT.   " no progress
      ENDIF.
      lv_count = lines( lt_objects ).
    ENDWHILE.
    r = |{ lv_recorded }{ lv_before } -> { lv_count } inactive after { lv_pass } pass(es)|
     && COND string( WHEN lv_count > 0 THEN fail( ` - ERROR: still inactive, see ADT Activate Inactive Objects` ) ).
  ENDMETHOD.


  METHOD fix.
    IF cs_issue-action IS INITIAL OR cs_issue-status = c_done.
      RETURN.
    ENDIF.
    " only chosen steps run: critical ones with an explicit go (P_FORCE, click, S_GO), safe ones in
    " dialog or with P_SAFE. The test run still shows what they would do, so the go can be given on
    " the basis of the test run and EXPLAIN
    IF i_test = abap_false AND may_execute( cs_issue-category ) = abap_false.
      cs_issue-result = COND #( WHEN is_critical( cs_issue-category ) = abap_true
                                THEN |GO NEEDED: critical - read EXPLAIN, then click the row, run with P_FORCE or set S_GO { cs_issue-category }|
                                ELSE |NOT SELECTED: run with P_SAFE or P_FORCE| ).
      cs_issue-status = c_open.
      RETURN.
    ENDIF.

    DATA(lv_result) = ``.
    CLEAR mv_failed.
    mv_critical = xsdbool( i_test = abap_false AND is_critical( cs_issue-category ) = abap_true ).
    CASE cs_issue-category.
      WHEN 'PKG_MISSING'.
        lv_result = create_package( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'PKG_ATTR'.
        lv_result = copy_package_attributes( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'PKG_LANG'.
        lv_result = set_package_language( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'PKG_TEXT'.
        lv_result = set_package_text( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'PKG_PARENT' OR 'PKG_REPARENT'.
        lv_result = set_package_parent( i_name = cs_issue-obj_name i_parent = cs_issue-devclass i_test = i_test ).
      WHEN 'PKG_OBSOLETE'.
        lv_result = delete_packages( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'FIORI_AUTH'.
        DATA(lv_fac) = fac_target( cs_issue-devclass ).
        " test run: the target package may come only with this run (PKG_MISSING runs before)
        IF i_test = abap_true AND package_exists( lv_fac ) = abap_false.
          lv_result = |Move to { lv_fac } (created before in the same run, PKG_MISSING)|.
        ELSE.
          lv_result = move_object( i_object = cs_issue-object
                                   i_name   = cs_issue-obj_name
                                   i_target = lv_fac
                                   i_test   = i_test ).
        ENDIF.
        IF i_test = abap_false AND mv_failed = abap_false.
          lv_result = |{ lv_result } / { record_object( i_object = cs_issue-object i_name = cs_issue-obj_name ) }|.
        ENDIF.
      WHEN 'REPO_MISSING'.
        " the kit creates the repository package first (PKG_MISSING): if that failed, abapGit would
        " create it itself - without parent, in component HOME, with the language version of the files
        IF i_test = abap_false AND package_exists( CONV #( cs_issue-obj_name ) ) = abap_false.
          lv_result = fail( |ERROR: package { cs_issue-obj_name } missing - see PKG_MISSING; not registered, otherwise | &&
                      |abapGit would create it without parent| ).
        ELSE.
          lv_result = register_repo( i_name = cs_issue-obj_name i_test = i_test ).
        ENDIF.
        " folders for a newer release: excluded right away from the remote file list, before the
        " first pull (the local packages do not exist yet)
        IF mv_failed = abap_false AND i_test = abap_false.
          lv_result = |{ lv_result } / { exclude_release_remote( i_name = cs_issue-obj_name i_test = i_test ) }|.
        ENDIF.
      WHEN 'TADIR_DELFLAG'.
        lv_result = clear_deletion_flag( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'REPO_RELEASE'.
        lv_result = exclude_release( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'RELEASE_OBJ'.
        lv_result = delete_release_content( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'REPO_PULL'.
        lv_result = pull_repo( i_name = cs_issue-obj_name i_test = i_test ).
        mv_gw_cache = xsdbool( mv_gw_cache = abap_true OR i_test = abap_false ).
      WHEN 'INACTIVE'.
        lv_result = activate_inactive( i_test ).
      WHEN 'UNINST_OBJ'.
        lv_result = purge_repo( i_name = cs_issue-obj_name i_test = i_test ).
        mv_gw_cache = xsdbool( mv_gw_cache = abap_true OR i_test = abap_false ).
      WHEN 'UNINST_PKG'.
        lv_result = delete_packages( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'UNINST_REPO'.
        lv_result = unregister_repo( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'UNINST_AIK'.
        lv_result = uninstall_aik( i_test ).
      WHEN 'PKG_RECORD'.
        lv_result = create_record_package( i_name = cs_issue-obj_name i_repo = cs_issue-devclass i_test = i_test ).
      WHEN 'TADIR_STALE'.
        lv_result = delete_tadir( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'ORPHAN_TADIR'.
        lv_result = delete_worklist( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test )
                 && ` / ` && delete_tadir( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'DRAFT_NOTADIR'.
        lv_result = delete_object_tables( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'NO_PACKAGE'.
        lv_result = move_package( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'LANG_DASH'.
        lv_result = set_language_version( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'WORKLIST'.
        lv_result = delete_worklist( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'KIT_UPDATE'.
        lv_result = update_kit_package( i_test ).
      WHEN 'KIT_OUTDATED'.
        lv_result = replace_kit( i_test ).
      WHEN 'GIT_EXIT'.
        lv_result = create_git_exit( i_test ).
      WHEN 'LP_CATALOG' OR 'LP_APP' OR 'SU24_MISSING' OR 'SU24_UPDATE' OR 'ROLE_UPDATE' OR 'BCAT_UPDATE' OR 'USER_ASSIGN'.
        lv_result = deployer_item( i_category = cs_issue-category i_object = cs_issue-object
                                   i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'UNINST_JOB'.
        lv_result = delete_jobs( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'UNINST_APPLOG'.
        lv_result = delete_app_logs( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'UNINST_LP'.
        lv_result = delete_lp( i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'G4BA_NOHASH'.
        lv_result = delete_object_tables( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test )
                 && ` / ` && delete_tadir( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN 'SRVB_NO_G4BA' OR 'TO_WORKLIST'.
        lv_result = insert_worklist( i_object = cs_issue-object i_name = cs_issue-obj_name i_test = i_test ).
      WHEN OTHERS.
        " never report "done" for a category without a repair (e.g. a name longer than the field)
        lv_result = fail( |ERROR: no repair implemented for category { cs_issue-category }| ).
    ENDCASE.

    CLEAR mv_critical.
    cs_issue-result = lv_result.
    IF mv_failed = abap_true.
      cs_issue-status = c_failed.
    ELSEIF i_test = abap_false.
      cs_issue-status = c_done.
    ELSE.
      cs_issue-status = c_tested.
    ENDIF.
  ENDMETHOD.


  METHOD find_user_mail.
    " ABAP-PRC specific (hint only, harmless for other projects): run and error mails go to the
    " creator of the run (the job user); without a mail address the notification step fails
    " (ZPRC_NOTIFICATION/004) - checked for the user running the kit
    SELECT SINGLE a~smtp_addr FROM usr21 AS u
      INNER JOIN adr6 AS a ON a~addrnumber = u~addrnumber AND a~persnumber = u~persnumber
      WHERE u~bname = @sy-uname AND a~smtp_addr <> @space
      INTO @DATA(lv_mail).
    IF sy-subrc <> 0.
      add( i_prio = 3 i_kind = c_follow i_category = 'USER_NO_MAIL' i_object = 'USER' i_name = CONV #( sy-uname )
           i_warn = abap_true
           i_info = |User { sy-uname } has no mail address (SU01): run and error mails of ABAP-PRC fail | &&
                    |(ZPRC_NOTIFICATION/004); maintain it for every user that schedules PRC jobs| ).
    ENDIF.
    CLEAR lv_mail.
  ENDMETHOD.


  METHOD detect_uninstall.
    " Uninstall (P_UNINST): repositories in reverse order of the installation descriptor (ABAP-PRC:
    " tests, demos, core, tools). A repository waits while repositories that depend on it are
    " installed. One step per repository and round: content (abapGit purge: objects, packages,
    " registration) -> left-over packages -> left-over registration. With all repositories also the
    " rest of the root tree (Fiori and authorization content); the empty root package stays for a new installation.
    DATA lt_waiting TYPE string_table.

    " the kit itself first (KIT_OUTDATED, KIT_UPDATE): the app deployer removes the launchpad content
    find_kit( ).
    IF line_exists( mt_issues[ prio = 0 ] ).
      RETURN.
    ENDIF.
    IF repo_selected( ) = abap_false.
      add( i_prio = 0 i_kind = c_uninst i_category = 'UNINST_NONE' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = `Uninstall: select the repositories to remove (S_REPO, empty = all)` ).
      RETURN.
    ENDIF.
    IF abapgit_installed( ) = abap_false OR git_pool( ) IS INITIAL.
      add( i_prio = 0 i_kind = c_uninst i_category = 'REPO_ERROR' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = COND #( WHEN mv_pool_error IS NOT INITIAL THEN mv_pool_error
                            ELSE `abapGit developer version missing (github.com/abapGit/abapGit)` ) ).
      RETURN.
    ENDIF.

    " locks in other requests: per repository below (UNINST_LOCKED), it stops before anything is deleted
    " all deployment data before anything is deleted (the purge removes the service bindings and job
    " catalogs that tie it to a repository)
    read_descriptors( ).

    DATA(lt_catalog) = repo_catalog( ).
    SORT lt_catalog BY step DESCENDING.
    " the first repository of the catalog (tools: the findings table of the kit) goes last, so a
    " run keeps its log while the others are removed
    DATA(lv_first_step) = COND i( WHEN lt_catalog IS NOT INITIAL THEN lt_catalog[ lines( lt_catalog ) ]-step ).
    DATA(lv_others)     = abap_false.
    LOOP AT lt_catalog INTO DATA(ls_repo).
      DATA(lv_name)       = CONV sobj_name( ls_repo-package ).
      DATA(lv_registered) = repo_registered( ls_repo-package ).
      DATA(lv_exists)     = package_exists( ls_repo-package ).
      CHECK lv_registered = abap_true OR lv_exists = abap_true.

      IF ls_repo-selected = abap_false.
        IF ls_repo-depends IS NOT INITIAL.
          APPEND LINES OF ls_repo-depends TO lt_waiting.
          add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_KEPT' i_object = 'DEVC' i_name = lv_name
               i_info = |{ ls_repo-name } stay installed, so { concat_lines_of( table = ls_repo-depends sep = `, ` ) } | &&
                        |stays as well (it is used)| ).
        ENDIF.
        CONTINUE.
      ENDIF.
      DATA(lv_others_before) = lv_others.
      IF ls_repo-step <> lv_first_step.
        lv_others = abap_true.
      ELSEIF lv_others = abap_true.
        add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_WAITING' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name } waits: uninstalled last (the kit's findings table is in it)| ).
        CONTINUE.
      ENDIF.
      IF line_exists( lt_waiting[ table_line = ls_repo-name ] ).
        add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_WAITING' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name } waits: the repositories that use it are uninstalled first| ).
        CONTINUE.
      ENDIF.
      " objects locked in another open request: CTS would refuse the deletion object by object (dozens
      " of abapGit errors) - stop before anything of the repository is deleted, with what to do
      DATA(lv_locks) = COND string( WHEN lv_exists = abap_true THEN tree_locks( ls_repo-package ) ).
      IF lv_locks IS NOT INITIAL.
        add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_LOCKED' i_object = 'DEVC' i_name = lv_name
             i_warn = abap_true
             i_info = |{ ls_repo-name }: nothing deleted - { lv_locks }. Release it in SE09 (or enter it as | &&
                      |request) and start the uninstall again| ).
        APPEND LINES OF ls_repo-depends TO lt_waiting.
        CONTINUE.
      ENDIF.

      " launchpad content (and the kit's role) first: the class that defines it goes with the purge
      DATA(lv_launchpad) = COND string( WHEN lv_exists = abap_true THEN lp_leftovers( ls_repo-package ) ).
      IF lv_launchpad IS NOT INITIAL.
        add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_LP' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: { lv_launchpad } - deleted before the repository|
             i_action = 'Delete launchpad content (API)' ).
        find_deployer( c_uninst ).
        content_of( EXPORTING i_root = ls_repo-package IMPORTING es_content = DATA(ls_lp_content) ).
        LOOP AT ls_lp_content-catalogs INTO DATA(ls_lp_catalog).
          DATA(lv_lp_refs) = catalog_references( i_catalog = ls_lp_catalog-id i_broken = abap_false ).
          IF lv_lp_refs IS NOT INITIAL.
            add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_LP_REF' i_object = 'UIAC'
                 i_name = CONV #( ls_lp_catalog-id )
                 i_info = |Used by business catalog(s) { lv_lp_refs }: they show nothing for these apps until | &&
                          |ABAP-PRC is installed again (same app IDs, references work again)| ).
          ENDIF.
        ENDLOOP.
        APPEND LINES OF ls_repo-depends TO lt_waiting.
        CONTINUE.
      ENDIF.
      " scheduled jobs and application logs of the repository: before the purge, which deletes the job
      " catalogs, programs and log objects that identify them. A job that runs its code: wait
      IF lv_exists = abap_true.
        DATA(lt_tree_jobs) = tree_jobs( ls_repo-package ).
        DATA(lv_running) = REDUCE i( INIT n = 0 FOR ls_tree_job IN lt_tree_jobs
                                     WHERE ( status = 'R' OR status = 'Y' ) NEXT n = n + 1 ).
        IF lv_running > 0.
          add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_JOB_RUN' i_object = 'DEVC' i_name = lv_name
               i_warn = abap_true
               i_info = |{ ls_repo-name }: { lv_running } job(s) running its code - the uninstall of the repository | &&
                        |waits; start it again when they have ended (SM37)| ).
          APPEND LINES OF ls_repo-depends TO lt_waiting.
          CONTINUE.
        ENDIF.
        IF lt_tree_jobs IS NOT INITIAL.
          add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_JOB' i_object = 'DEVC' i_name = lv_name
               i_info = |{ ls_repo-name }: { lines( lt_tree_jobs ) } scheduled job(s) - deleted before the repository|
               i_action = 'Delete scheduled jobs' ).
          APPEND LINES OF ls_repo-depends TO lt_waiting.
          CONTINUE.
        ENDIF.
        DATA(lr_log_objects) = tree_log_objects( ls_repo-package ).
        IF lr_log_objects IS NOT INITIAL.
          SELECT COUNT(*) FROM balhdr WHERE object IN @lr_log_objects INTO @DATA(lv_logs).
          IF lv_logs > 0.
            add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_APPLOG' i_object = 'DEVC' i_name = lv_name
                 i_info = |{ ls_repo-name }: { lv_logs } application log(s) in client { sy-mandt } - | &&
                          |deleted before the repository|
                 i_action = 'Delete application logs' ).
            APPEND LINES OF ls_repo-depends TO lt_waiting.
            CONTINUE.
          ENDIF.
        ENDIF.
      ENDIF.
      DATA(lv_objects)  = COND i( WHEN lv_exists = abap_true THEN lines( release_content( ls_repo-package ) ) ).
      DATA(lv_packages) = COND i( WHEN lv_exists = abap_true THEN lines( subtree( ls_repo-package ) ) ).
      " only authorization objects left that roles still use: they stay (deleting them is refused
      " and would break the roles); the repository counts as uninstalled
      IF lv_objects > 0.
        auth_in_use( EXPORTING i_package  = ls_repo-package
                     IMPORTING et_objects = DATA(lt_auth_kept) e_users = DATA(lv_auth_users) ).
        " deletion flags of the purge are still there (a run that stopped at the kept objects):
        " UNINST_OBJ runs once more and removes them, otherwise a new installation keeps them
        DATA lr_kept_tree TYPE RANGE OF devclass.
        lr_kept_tree = VALUE #( FOR lv_kept_pkg IN subtree( ls_repo-package ) ( sign = 'I' option = 'EQ' low = lv_kept_pkg ) ).
        SELECT SINGLE @abap_true FROM tadir
          WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_kept_tree AND delflag = 'X'
          INTO @DATA(lv_kept_delflag).
        IF lt_auth_kept IS NOT INITIAL AND lv_objects <= lines( lt_auth_kept ) AND lv_kept_delflag = abap_false.
          add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_AUTH_KEPT' i_object = 'DEVC' i_name = lv_name
               i_warn = abap_true
               i_info = |{ ls_repo-name }: { concat_lines_of( table = lt_auth_kept sep = `, ` ) } stay, used by | &&
                        |{ lv_auth_users } - the rest of the repository is gone| ).
          " counts as uninstalled: the repository of the kit's findings table need not wait for it
          lv_others = lv_others_before.
          CONTINUE.
        ENDIF.
        CLEAR lv_kept_delflag.
      ENDIF.
      IF lv_objects > 0 OR ( lv_registered = abap_true AND lv_packages > 0 ).
        add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_OBJ' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: { lv_objects } object(s) in { lv_packages } package(s) - deleted with their data|
             i_action = 'Delete content (abapGit)' ).
      ELSEIF lv_packages > 0.
        add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_PKG' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: { lv_packages } empty package(s) left|
             i_action = 'Delete packages' ).
      ELSE.
        add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_REPO' i_object = 'DEVC' i_name = lv_name
             i_info = |{ ls_repo-name }: objects gone, still registered in abapGit|
             i_action = 'Unregister in abapGit' ).
      ENDIF.
      APPEND LINES OF ls_repo-depends TO lt_waiting.
    ENDLOOP.

    " rest of the root tree (Fiori and authorization content): only when all repositories go and are gone
    CHECK all_selected( ) = abap_true.
    LOOP AT mt_issues TRANSPORTING NO FIELDS WHERE kind = c_uninst AND action IS NOT INITIAL.
      RETURN.
    ENDLOOP.
    CHECK package_exists( p_all ) = abap_true.
    DATA(lv_root_objects)  = lines( release_content( p_all ) ).
    DATA(lv_root_packages) = lines( subtree( p_all ) ) - 1.
    " catalogs of the installation descriptor that are left go first (launchpad API, like UNINST_LP
    " of a repository; with P_LPBAS/P_LPUSR also the deployer's steps My user and Basis)
    DATA(lv_root_launchpad) = lp_leftovers( p_all ).
    IF lv_root_launchpad IS NOT INITIAL.
      add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_LP' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |Root tree: { lv_root_launchpad } - deleted before the rest|
           i_action = 'Delete launchpad content (API)' ).
      find_deployer( c_uninst ).
      RETURN.
    ENDIF.
    " authorization objects kept for roles (UNINST_AUTH_KEPT) stay with their packages
    " (deletion flags still there: UNINST_OBJ once more, it removes them)
    auth_in_use( EXPORTING i_package = p_all IMPORTING et_objects = DATA(lt_root_kept) ).
    DATA lr_root_tree TYPE RANGE OF devclass.
    lr_root_tree = VALUE #( FOR lv_root_pkg IN subtree( p_all ) ( sign = 'I' option = 'EQ' low = lv_root_pkg ) ).
    SELECT SINGLE @abap_true FROM tadir
      WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_root_tree AND delflag = 'X'
      INTO @DATA(lv_root_delflag).
    IF lt_root_kept IS NOT INITIAL AND lv_root_objects <= lines( lt_root_kept ).
      CHECK lv_root_delflag = abap_true.
      add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_OBJ' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |Root tree: only authorization objects kept for roles left - deletion flags of the request removed|
           i_action = 'Delete content (abapGit)' ).
      RETURN.
    ENDIF.
    IF lv_root_objects > 0.
      add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_OBJ' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |Root tree: { lv_root_objects } object(s) outside the repositories (Fiori and authorization content)|
           i_action = 'Delete content (abapGit)' ).
    ELSEIF lv_root_packages > 0.
      add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_PKG' i_object = 'DEVC' i_name = CONV #( p_all )
           i_info = |Root tree: { lv_root_packages } empty package(s) left (the root package stays)|
           i_action = 'Delete packages' ).
    ENDIF.
  ENDMETHOD.


  METHOD repo_registered.
    DATA lv_found  TYPE abap_bool.
    DATA lv_url    TYPE string.
    DATA lv_branch TYPE string.
    DATA lv_error  TYPE string.
    DATA(lv_pool) = git_pool( ).
    CHECK lv_pool IS NOT INITIAL.
    PERFORM repo_info IN PROGRAM (lv_pool) USING i_package CHANGING lv_found lv_url lv_branch lv_error.
    r = lv_found.
  ENDMETHOD.


  METHOD purge_repo.
    " abapGit purge: all objects of the repository (sorted by dependencies) incl. its packages,
    " then the registration. What is left (an object that needs another one gone first) is
    " deleted with the kit's own passes; without registration (or the root tree) only the latter
    DATA lt_messages TYPE string_table.
    DATA(lv_package)    = CONV devclass( i_name ).
    DATA(lv_registered) = repo_registered( lv_package ).
    DATA(lv_before)     = lines( release_content( lv_package ) ).
    IF i_test = abap_true.
      r = |{ COND string( WHEN lv_registered = abap_true THEN `abapGit purge` ELSE `abapGit delete` ) } | &&
          |of { lv_before } object(s) and their packages| &&
          COND string( WHEN p_trkorr IS NOT INITIAL THEN |, request { p_trkorr }| ).
      RETURN.
    ENDIF.

    DATA(lv_pool)  = git_pool( ).
    DATA(lv_error) = ``.
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_tree IN subtree( lv_package ) ( sign = 'I' option = 'EQ' low = lv_tree ) ).
    " directory entries whose object is already gone (a run that stopped halfway) go first: abapGit
    " cannot delete them and stops the run (WAPA: ASSERT after CL_O2_API_APPLICATION=>LOAD)
    remove_ghosts( lv_package ).
    IF lv_registered = abap_true.
      PERFORM repo_purge IN PROGRAM (lv_pool) USING lv_package p_trkorr CHANGING lt_messages lv_error.
      add_log( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_LOG' i_name = i_name it_lines = lt_messages ).
    ENDIF.

    DATA(lv_rest) = ``.
    IF package_exists( lv_package ) = abap_true AND release_content( lv_package ) IS NOT INITIAL.
      lv_rest = delete_release_content( i_name = i_name i_test = abap_false ).
    ENDIF.
    DATA(lv_left) = COND i( WHEN package_exists( lv_package ) = abap_true
                            THEN lines( release_content( lv_package ) ) ).
    " authorization objects that roles still use stay (UNINST_AUTH_KEPT): the rest counts as done
    DATA lt_kept TYPE string_table.
    IF lv_left > 0.
      auth_in_use( EXPORTING i_package = lv_package IMPORTING et_objects = lt_kept ).
    ENDIF.
    DATA(lv_kept) = COND i( WHEN lv_left <= lines( lt_kept ) THEN lv_left ).
    " the purge deletes the packages as well, so UNINST_PKG does not run: the TADIR entries with
    " deletion flag of the open request are removed here (the request keeps the deletion).
    " Otherwise a new installation within the same request keeps the flag on objects whose
    " handler does not reset it (AUTH, SUSO) - a transport would delete them in the follow-on system
    IF lv_left = lv_kept AND mv_critical = abap_true AND lr_tree IS NOT INITIAL.
      DELETE FROM tadir WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_tree AND delflag = 'X'.
      COMMIT WORK.
    ENDIF.
    IF lv_left > 0 AND lv_left = lv_kept.
      " the delete passes tried the kept objects too: their refusal is expected, not an error
      r = |{ lv_before - lv_left } object(s) deleted, { lv_left } authorization object(s) kept for roles | &&
          |(UNINST_AUTH_KEPT)|.
      RETURN.
    ENDIF.
    " fewer objects left = progress: the next round goes on (an object may only go once another
    " one is gone, e.g. an authorization field after its authorization object); none = error
    DATA(lv_locks) = COND string( WHEN lv_left >= lv_before AND lv_left > 0 THEN tree_locks( lv_package ) ).
    IF lv_locks IS NOT INITIAL.
      r = fail( |ERROR: nothing deleted - { lv_locks }: release it in SE09 (or enter it as request) and | &&
                |start the uninstall again| ).
      RETURN.
    ENDIF.
    r = COND #( WHEN lv_left >= lv_before AND lv_left > 0
                THEN fail( |ERROR: { lv_left } of { lv_before } object(s) left| ) &&
                     COND string( WHEN lv_error IS NOT INITIAL THEN |, { lv_error }| ) &&
                     COND string( WHEN lv_rest IS NOT INITIAL THEN |; { lv_rest }| )
                WHEN lv_left > 0
                THEN |{ lv_before } -> { lv_left } object(s), the next round goes on (see UNINST_LOG/PULL_LOG)|
                ELSE |{ lv_before } object(s) deleted| &&
                     COND string( WHEN lv_registered = abap_true THEN ` (abapGit purge)` ) &&
                     COND string( WHEN lv_rest IS NOT INITIAL THEN |; rest: { lv_rest }| ) ).
  ENDMETHOD.


  METHOD delete_packages.
    " left-over packages bottom-up (subpackages before their parent) via the abapGit API;
    " the root package itself stays (a new installation needs it)
    DATA lt_messages TYPE string_table.
    DATA(lt_tree) = subtree( CONV #( i_name ) ).
    DELETE lt_tree WHERE table_line = p_all.
    IF i_test = abap_true.
      r = |Delete { lines( lt_tree ) } package(s) bottom-up|.
      RETURN.
    ENDIF.

    " objects deleted in an open request keep their TADIR entry with deletion flag until the request
    " is released (CTS) - a package with such entries cannot be deleted. On uninstall they go; the
    " request still records the deletion
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_tree IN lt_tree ( sign = 'I' option = 'EQ' low = lv_tree ) ).
    IF lr_tree IS NOT INITIAL.
      DELETE FROM tadir WHERE pgmid = 'R3TR' AND object <> 'DEVC' AND devclass IN @lr_tree AND delflag = 'X'.
      COMMIT WORK.
    ENDIF.

    DATA(lv_pool)  = git_pool( ).
    DATA(lv_error) = ``.
    DATA(lv_index) = lines( lt_tree ).
    WHILE lv_index > 0.
      DATA(lt_list) = VALUE string_table( ( |DEVC\|{ lt_tree[ lv_index ] }\|{ lt_tree[ lv_index ] }| ) ).
      PERFORM objects_delete IN PROGRAM (lv_pool) USING lt_list p_trkorr CHANGING lt_messages lv_error.
      lv_index -= 1.
    ENDWHILE.
    SORT lt_messages.
    DELETE ADJACENT DUPLICATES FROM lt_messages.
    LOOP AT lt_messages INTO DATA(lv_message).
      add( i_prio = 2 i_kind = c_uninst i_category = 'UNINST_LOG' i_object = 'DEVC' i_name = i_name
           i_info = lv_message ).
    ENDLOOP.

    DATA(lv_left) = 0.
    LOOP AT lt_tree INTO DATA(lv_pack).
      IF package_exists( lv_pack ) = abap_true.
        lv_left += 1.
      ENDIF.
    ENDLOOP.
    r = COND #( WHEN lv_left > 0
                THEN fail( |ERROR: { lv_left } of { lines( lt_tree ) } package(s) left| ) &&
                     COND string( WHEN lv_error IS NOT INITIAL THEN |, { lv_error }| )
                ELSE |{ lines( lt_tree ) } package(s) deleted| ).
  ENDMETHOD.


  METHOD unregister_repo.
    IF i_test = abap_true.
      r = `Remove the registration in abapGit (the objects are gone)`.
      RETURN.
    ENDIF.
    DATA(lv_pool)    = git_pool( ).
    DATA(lv_package) = CONV devclass( i_name ).
    DATA(lv_error)   = ``.
    PERFORM repo_delete IN PROGRAM (lv_pool) USING lv_package CHANGING lv_error.
    r = COND #( WHEN lv_error IS NOT INITIAL                THEN fail( |ERROR: { lv_error }| )
                WHEN repo_registered( lv_package ) = abap_true THEN fail( `ERROR: still registered in abapGit` )
                ELSE `Unregistered in abapGit` ).
  ENDMETHOD.


  METHOD find_deletion_flag.
    " Prio 2 - TADIR entry with deletion flag although the object exists (e.g. deleted, the request
    " was cleaned up and a pull created it again): abapGit treats it as missing and wants to pull it
    " on every run. Checked only for types with a known primary table.
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_pack IN root_tree( ) ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    CHECK lr_tree IS NOT INITIAL.
    DATA(lt_primary) = primary_tables( ).
    SELECT object, obj_name, devclass FROM tadir
      WHERE pgmid = 'R3TR' AND delflag = 'X' AND devclass IN @lr_tree
      INTO TABLE @DATA(lt_flagged).
    LOOP AT lt_flagged INTO DATA(ls_flagged).
      READ TABLE lt_primary INTO DATA(ls_primary) WITH KEY object = ls_flagged-object.
      CHECK sy-subrc = 0.
      CHECK object_exists( i_object = ls_flagged-object i_name = ls_flagged-obj_name
                           i_table  = ls_primary-table  i_field = ls_primary-field ) = abap_true.
      add( i_prio = 2 i_kind = c_install i_category = 'TADIR_DELFLAG' i_object = ls_flagged-object
           i_name = ls_flagged-obj_name i_devclass = ls_flagged-devclass
           i_info = |Object exists ({ ls_primary-table }), but its TADIR entry has the deletion flag: | &&
                    |abapGit sees it as missing|
           i_action = 'Clear deletion flag' ).
    ENDLOOP.

    " stale entries: deletion flag, object gone, in no open request (released or deleted). CTS
    " still treats the name as recorded - a new package demands change recording, a new object
    " finds no task. Packages of the tree may be gone already: names from S_PREF as well
    DATA lt_stale LIKE lt_flagged.
    SELECT object, obj_name, devclass FROM tadir
      WHERE pgmid = 'R3TR' AND delflag = 'X' AND devclass IN @lr_tree
      INTO TABLE @lt_stale.
    IF s_pref[] IS NOT INITIAL.
      SELECT object, obj_name, devclass FROM tadir
        WHERE pgmid = 'R3TR' AND delflag = 'X' AND obj_name IN @s_pref
        APPENDING TABLE @lt_stale.
    ENDIF.
    SORT lt_stale BY object obj_name.
    DELETE ADJACENT DUPLICATES FROM lt_stale COMPARING object obj_name.
    LOOP AT lt_stale INTO DATA(ls_stale).
      IF ls_stale-object = 'DEVC'.
        CHECK package_exists( CONV #( ls_stale-obj_name ) ) = abap_false.
      ELSE.
        READ TABLE lt_primary INTO DATA(ls_prim) WITH KEY object = ls_stale-object.
        CHECK sy-subrc = 0.        " unknown type: existence not checkable, left alone
        CHECK object_exists( i_object = ls_stale-object i_name = ls_stale-obj_name
                             i_table  = ls_prim-table   i_field = ls_prim-field ) = abap_false.
      ENDIF.
      SELECT SINGLE e~trkorr FROM e071 AS e INNER JOIN e070 AS h ON h~trkorr = e~trkorr
        WHERE e~pgmid = 'R3TR' AND e~object = @ls_stale-object AND e~obj_name = @ls_stale-obj_name
          AND h~trstatus IN ('D','L')
        INTO @DATA(lv_open_request).
      CHECK sy-subrc <> 0.
      add( i_prio = 2 i_kind = c_install i_category = 'TADIR_STALE' i_object = ls_stale-object
           i_name = ls_stale-obj_name i_devclass = ls_stale-devclass
           i_info = |Object gone, TADIR entry with deletion flag in no open request: CTS still treats | &&
                    |the name as recorded (new package/object would fail)|
           i_action = 'Delete TADIR entry (API)' ).
      CLEAR lv_open_request.
    ENDLOOP.
  ENDMETHOD.


  METHOD find_foreign_locks.
    " objects of the installation locked in another open request than P_TRKORR (a task counts
    " for its request): one hint per request. Objects that exist outside the tree are not ours
    " (e.g. a Z*_PRC_* object of another application) and are skipped
    CHECK s_pref[] IS NOT INITIAL.
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_pack IN root_tree( ) ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    SELECT h~trkorr, h~strkorr, e~object, e~obj_name
      FROM e071 AS e INNER JOIN e070 AS h ON h~trkorr = e~trkorr
      WHERE e~pgmid = 'R3TR' AND h~trstatus IN ('D','L') AND e~obj_name IN @s_pref
      INTO TABLE @DATA(lt_locks).
    TYPES: BEGIN OF ty_req,
             request TYPE trkorr,
             count   TYPE i,
             names   TYPE string,
           END OF ty_req.
    DATA lt_req TYPE SORTED TABLE OF ty_req WITH UNIQUE KEY request.
    LOOP AT lt_locks INTO DATA(ls_lock).
      DATA(lv_request) = COND trkorr( WHEN ls_lock-strkorr IS NOT INITIAL THEN ls_lock-strkorr ELSE ls_lock-trkorr ).
      CHECK lv_request <> p_trkorr.
      " APIS: name = object name + type
      DATA(lv_obj_name) = ls_lock-obj_name.
      DATA(lv_object)   = ls_lock-object.
      IF ls_lock-object = 'APIS'.
        SPLIT condense( ls_lock-obj_name ) AT space INTO DATA(lv_api_name) DATA(lv_api_type).
        lv_obj_name = lv_api_name.
        lv_object   = lv_api_type.
      ENDIF.
      SELECT SINGLE devclass, delflag FROM tadir
        WHERE pgmid = 'R3TR' AND object = @lv_object AND obj_name = @lv_obj_name
        INTO @DATA(ls_dir).
      IF sy-subrc = 0 AND ls_dir-delflag IS INITIAL AND lr_tree IS NOT INITIAL.
        CHECK ls_dir-devclass IN lr_tree.
      ENDIF.
      READ TABLE lt_req ASSIGNING FIELD-SYMBOL(<ls_req>) WITH KEY request = lv_request.
      IF sy-subrc <> 0.
        INSERT VALUE #( request = lv_request ) INTO TABLE lt_req ASSIGNING <ls_req>.
      ENDIF.
      <ls_req>-count += 1.
      IF <ls_req>-count <= 3.
        <ls_req>-names = |{ <ls_req>-names }{ COND string( WHEN <ls_req>-names IS NOT INITIAL THEN `, ` ) }| &&
                         |{ ls_lock-object } { condense( ls_lock-obj_name ) }|.
      ENDIF.
      CLEAR: ls_dir, lv_api_name, lv_api_type.
    ENDLOOP.
    LOOP AT lt_req INTO DATA(ls_req).
      SELECT SINGLE as4user FROM e070 WHERE trkorr = @ls_req-request INTO @DATA(lv_owner).
      add( i_prio = 2 i_kind = c_follow i_category = 'LOCK_FOREIGN' i_object = 'TRKO'
           i_name = CONV #( ls_req-request )
           i_info = |Request { ls_req-request } ({ lv_owner }): { ls_req-count } object(s) of the installation | &&
                    |locked there, e.g. { ls_req-names } - CTS records them only there, not in P_TRKORR. | &&
                    |Release it or merge it into P_TRKORR (SE09) before (un)installing| ).
      CLEAR lv_owner.
    ENDLOOP.
  ENDMETHOD.


  METHOD tree_locks.
    " objects of the package tree locked in another open request than P_TRKORR (a task counts for
    " its request): "N object(s) locked in open request X (OWNER)", several requests joined by "; "
    TYPES: BEGIN OF ty_key,
             object   TYPE trobjtype,
             obj_name TYPE trobj_name,
           END OF ty_key.
    TYPES: BEGIN OF ty_req,
             request TYPE trkorr,
             owner   TYPE tr_as4user,
             count   TYPE i,
           END OF ty_req.
    DATA lt_keys TYPE STANDARD TABLE OF ty_key WITH EMPTY KEY.
    DATA lt_req  TYPE SORTED TABLE OF ty_req WITH UNIQUE KEY request.
    DATA lr_tree TYPE RANGE OF devclass.
    lr_tree = VALUE #( FOR lv_pack IN subtree( i_package ) ( sign = 'I' option = 'EQ' low = lv_pack ) ).
    CHECK lr_tree IS NOT INITIAL.
    SELECT object, obj_name FROM tadir
      WHERE pgmid = 'R3TR' AND devclass IN @lr_tree AND delflag = @space
      INTO TABLE @DATA(lt_dir).
    lt_keys = VALUE #( FOR ls_dir IN lt_dir ( object = ls_dir-object obj_name = ls_dir-obj_name ) ).
    CHECK lt_keys IS NOT INITIAL.
    SELECT e~trkorr, h~strkorr, h~as4user, e~object, e~obj_name
      FROM e071 AS e INNER JOIN e070 AS h ON h~trkorr = e~trkorr
      FOR ALL ENTRIES IN @lt_keys
      WHERE e~pgmid = 'R3TR' AND e~object = @lt_keys-object AND e~obj_name = @lt_keys-obj_name
        AND h~trstatus IN ('D','L')
      INTO TABLE @DATA(lt_locks).
    LOOP AT lt_locks INTO DATA(ls_lock).
      DATA(lv_request) = COND trkorr( WHEN ls_lock-strkorr IS NOT INITIAL THEN ls_lock-strkorr ELSE ls_lock-trkorr ).
      CHECK lv_request <> p_trkorr.
      READ TABLE lt_req ASSIGNING FIELD-SYMBOL(<ls_req>) WITH KEY request = lv_request.
      IF sy-subrc <> 0.
        INSERT VALUE #( request = lv_request owner = ls_lock-as4user ) INTO TABLE lt_req ASSIGNING <ls_req>.
      ENDIF.
      <ls_req>-count += 1.
    ENDLOOP.
    LOOP AT lt_req INTO DATA(ls_req).
      r = |{ r }{ COND string( WHEN r IS NOT INITIAL THEN `; ` ) }{ ls_req-count } object(s) locked in open | &&
          |request { ls_req-request } ({ ls_req-owner })|.
    ENDLOOP.
  ENDMETHOD.


  METHOD add_log.
    " abapGit messages: one readable summary row (which objects, why, what to do); the messages
    " themselves follow as LOG_DETAIL rows - saved with the run, shown only by a double-click on the summary row
    CHECK it_lines IS NOT INITIAL.
    add( i_prio = i_prio i_kind = i_kind i_category = i_category i_object = 'DEVC' i_name = i_name
         i_info = log_summary( it_lines ) ).
    LOOP AT it_lines INTO DATA(lv_line).
      add( i_prio = i_prio i_kind = i_kind i_category = 'LOG_DETAIL' i_object = 'DEVC' i_name = i_name
           i_info = lv_line ).
    ENDLOOP.
  ENDMETHOD.


  METHOD log_summary.
    " abapGit messages look like "E BDEF ZR_X Deletion of object ZR_X failed": count the objects with
    " errors, name three, and give the cause - for a lock in another request with what to do
    DATA lt_objects TYPE SORTED TABLE OF string WITH UNIQUE KEY table_line.
    DATA lv_request TYPE trkorr.
    DATA lv_cause   TYPE string.
    DATA lv_first   TYPE string.
    DATA lv_errors  TYPE i.
    LOOP AT it_lines INTO DATA(lv_line) WHERE table_line CP 'E *' OR table_line CP 'A *'.
      lv_errors += 1.
      FIND PCRE `^[EA] ([A-Z0-9]{4}) (\S+) (.*)$` IN lv_line SUBMATCHES DATA(lv_type) DATA(lv_name) DATA(lv_text).
      IF sy-subrc = 0.
        INSERT |{ lv_type } { lv_name }| INTO TABLE lt_objects.
      ELSE.
        lv_text = lv_line+2.
      ENDIF.
      IF lv_request IS INITIAL.
        FIND PCRE `locked in request (\w+)` IN lv_line SUBMATCHES DATA(lv_locked).
        IF sy-subrc = 0.
          lv_request = lv_locked.
        ENDIF.
      ENDIF.
      " the generic "Deletion of object ... failed" names no cause: prefer the first specific text
      IF lv_cause IS INITIAL AND lv_text NP '*of object * failed*'.
        lv_cause = lv_text.
      ENDIF.
      IF lv_first IS INITIAL.
        lv_first = lv_text.
      ENDIF.
      CLEAR: lv_type, lv_name, lv_text, lv_locked.
    ENDLOOP.
    DATA(lv_details) = |(double-click the row: { lines( it_lines ) } abapGit message(s))|.
    IF lv_errors = 0.
      r = |abapGit: no errors { lv_details }|.
      RETURN.
    ENDIF.
    DATA(lv_examples) = ``.
    LOOP AT lt_objects INTO DATA(lv_object) TO 3.
      lv_examples = |{ lv_examples }{ COND string( WHEN lv_examples IS NOT INITIAL THEN `, ` ) }{ lv_object }|.
    ENDLOOP.
    DATA(lv_what) = COND string( WHEN lt_objects IS NOT INITIAL
                                 THEN |{ lines( lt_objects ) } object(s) failed (e.g. { lv_examples })|
                                 ELSE |{ lv_errors } error(s)| ).
    IF lv_request IS NOT INITIAL.
      " a task counts for its request
      SELECT SINGLE strkorr, as4user FROM e070 WHERE trkorr = @lv_request INTO @DATA(ls_request).
      IF ls_request-strkorr IS NOT INITIAL.
        lv_request = ls_request-strkorr.
      ENDIF.
      r = |{ lv_what }: locked in open request { lv_request } ({ ls_request-as4user }) - release it in SE09 | &&
          |(or enter it as request) and start the run again { lv_details }|.
      RETURN.
    ENDIF.
    r = |{ lv_what }: { COND string( WHEN lv_cause IS NOT INITIAL THEN lv_cause ELSE lv_first ) } { lv_details }|.
  ENDMETHOD.


  METHOD clear_deletion_flag.
    " via TR_TADIR_INTERFACE (IV_DELFLAG), then the object goes into P_TRKORR
    CALL FUNCTION 'TR_TADIR_INTERFACE'
      EXPORTING
        wi_test_modus     = i_test
        wi_tadir_pgmid    = 'R3TR'
        wi_tadir_object   = i_object
        wi_tadir_obj_name = i_name
        iv_delflag        = space
      EXCEPTIONS
        OTHERS            = 1.
    IF i_test = abap_true.
      r = |Clear the deletion flag (TR_TADIR_INTERFACE, else directly)| &&
          COND string( WHEN p_trkorr IS NOT INITIAL THEN |, record in { p_trkorr }| ).
      RETURN.
    ENDIF.
    " the API ignores IV_DELFLAG for entries locked in an open request: check the result and set
    " it directly if needed (critical category, runs only with go)
    SELECT SINGLE delflag FROM tadir
      WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @i_name
      INTO @DATA(lv_flag).
    IF lv_flag = abap_true.
      UPDATE tadir SET delflag = @space
        WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @i_name AND delflag = 'X'.
      IF sy-subrc <> 0.
        r = fail( `ERROR: TADIR entry not changed` ).
        RETURN.
      ENDIF.
    ENDIF.
    r = |Deletion flag cleared / { record_object( i_object = i_object i_name = i_name ) }|.
  ENDMETHOD.


  METHOD record_object.
    " record the object in P_TRKORR (like saving it in SE80/ADT) so that a transport landscape
    " gets the same state; objects of local packages ($TMP, no recording) are skipped
    IF p_trkorr IS INITIAL.
      r = `not recorded (no request P_TRKORR)`.
      RETURN.
    ENDIF.
    SELECT SINGLE devclass FROM tadir
      WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @i_name
      INTO @DATA(lv_devclass).
    SELECT SINGLE korrflag FROM tdevc WHERE devclass = @lv_devclass INTO @DATA(lv_korrflag).
    IF lv_korrflag IS INITIAL.
      r = `not recorded (local package)`.
      RETURN.
    ENDIF.
    CALL FUNCTION 'RS_CORR_INSERT'
      EXPORTING
        object                   = i_name
        object_class             = i_object
        global_lock              = abap_true
        devclass                 = lv_devclass
        korrnum                  = p_trkorr
        use_korrnum_immediatedly = abap_true
        suppress_dialog          = abap_true
      EXCEPTIONS
        OTHERS                   = 1.
    r = COND #( WHEN sy-subrc = 0 THEN |recorded in { p_trkorr }| ELSE fail( |ERROR record: { last_message( ) }| ) ).
  ENDMETHOD.


  METHOD delete_tadir.
    IF tadir_exists( i_object = i_object i_name = i_name ) = abap_false.
      r = `TADIR: no entry`.
      RETURN.
    ENDIF.
    CALL FUNCTION 'TR_TADIR_INTERFACE'
      EXPORTING
        wi_delete_tadir_entry = abap_true
        wi_test_modus         = i_test
        wi_tadir_pgmid        = 'R3TR'
        wi_tadir_object       = i_object
        wi_tadir_obj_name     = i_name
      EXCEPTIONS
        OTHERS                = 1.
    IF sy-subrc = 0.
      r = COND #( WHEN i_test = abap_true THEN `TADIR: can be deleted` ELSE `TADIR deleted` ).
    ELSE.
      r = fail( |ERROR TADIR: { last_message( ) }| ).
    ENDIF.
  ENDMETHOD.


  METHOD delete_object_tables.
    DATA lv_count TYPE i.
    DATA lv_total TYPE i.

    SELECT tobj_name FROM objsl
      WHERE objectname = @i_object AND objecttype = 'L' AND tobject = 'TABU'
      INTO TABLE @DATA(lt_tables).
    LOOP AT lt_tables INTO DATA(lv_tobj).
      DATA(lv_table) = CONV tabname( lv_tobj ).
      DATA(lv_field) = VALUE fieldname( ).
      TRY.
          DATA(lo_struct) = CAST cl_abap_structdescr( cl_abap_typedescr=>describe_by_name( lv_table ) ).
          LOOP AT lo_struct->get_ddic_field_list( ) INTO DATA(ls_field) WHERE keyflag = abap_true.
            CHECK ls_field-datatype <> 'CLNT'.
            lv_field = ls_field-fieldname.
            EXIT.
          ENDLOOP.
        CATCH cx_root.
          CONTINUE.
      ENDTRY.
      CHECK lv_field IS NOT INITIAL.
      DATA(lv_where) = |{ lv_field } = '{ i_name }'|.
      TRY.
          IF i_test = abap_true.
            SELECT COUNT(*) FROM (lv_table) WHERE (lv_where) INTO @lv_count.
          ELSE.
            DELETE FROM (lv_table) WHERE (lv_where).
            lv_count = sy-dbcnt.
          ENDIF.
          lv_total += lv_count.
        CATCH cx_sy_dynamic_osql_error.
      ENDTRY.
    ENDLOOP.

    r = |{ lv_total } row(s) { COND string( WHEN i_test = abap_true THEN `to delete` ELSE `deleted` ) }|
     && ` / ` && delete_worklist( i_object = i_object i_name = i_name i_test = i_test ).
  ENDMETHOD.


  METHOD delete_worklist.
    SELECT COUNT(*) FROM dwinactiv
      WHERE object = @i_object AND obj_name = @i_name
      INTO @DATA(lv_count).
    IF lv_count = 0.
      r = `Worklist: no entry`.
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Worklist: { lv_count } entry/entries|.
      RETURN.
    ENDIF.
    CALL FUNCTION 'RS_DELETE_FROM_WORKING_AREA'
      EXPORTING
        object                 = i_object
        obj_name               = CONV trobj_name( i_name )
        immediate              = abap_true
        actualize_working_area = abap_true
      EXCEPTIONS
        OTHERS                 = 1.
    r = COND #( WHEN sy-subrc = 0 THEN `Worklist cleaned up` ELSE fail( |ERROR worklist: { sy-subrc }| ) ).
  ENDMETHOD.


  METHOD insert_worklist.
    IF i_test = abap_true.
      r = `Will be added to the worklist`.
      RETURN.
    ENDIF.
    CALL FUNCTION 'RS_INSERT_INTO_WORKING_AREA'
      EXPORTING
        object            = i_object
        obj_name          = CONV trobj_name( i_name )
      EXCEPTIONS
        wrong_object_name = 1
        OTHERS            = 2.
    r = COND #( WHEN sy-subrc = 0 THEN `Added to the worklist - activate now` ELSE fail( |ERROR: { last_message( ) }| ) ).
  ENDMETHOD.


  METHOD move_package.
    IF p_target IS INITIAL.
      r = fail( `ERROR: target package P_TARGET missing` ).
      RETURN.
    ENDIF.
    CALL FUNCTION 'TR_TADIR_INTERFACE'
      EXPORTING
        wi_test_modus     = i_test
        wi_tadir_pgmid    = 'R3TR'
        wi_tadir_object   = i_object
        wi_tadir_obj_name = i_name
        wi_tadir_devclass = p_target
      EXCEPTIONS
        OTHERS            = 1.
    IF sy-subrc = 0.
      r = |{ COND string( WHEN i_test = abap_true THEN `Possible:` ELSE `Moved:` ) } { p_target }|.
    ELSE.
      r = fail( |ERROR: { last_message( ) }| ).
    ENDIF.
  ENDMETHOD.


  METHOD set_language_version.
    DATA lv_count TYPE i.
    DATA(lv_table) = SWITCH tabname( i_object WHEN 'TABL' THEN 'DD02L' WHEN 'DDLS' THEN 'DDDDLSRC' ).
    DATA(lv_field) = SWITCH fieldname( i_object WHEN 'TABL' THEN 'TABNAME' WHEN 'DDLS' THEN 'DDLNAME' ).
    DATA(lv_where) = |{ lv_field } = '{ i_name }' AND ABAP_LANGUAGE_VERSION = '-'|.
    DATA(lv_set)   = |ABAP_LANGUAGE_VERSION = '{ p_langv }'|.
    TRY.
        IF i_test = abap_true.
          SELECT COUNT(*) FROM (lv_table) WHERE (lv_where) INTO @lv_count.
          r = |{ lv_count } row(s) in { lv_table } to change|.
        ELSE.
          UPDATE (lv_table) SET (lv_set) WHERE (lv_where).
          r = |{ sy-dbcnt } row(s) in { lv_table } changed - activate or delete the object now|.
        ENDIF.
      CATCH cx_sy_dynamic_osql_error INTO DATA(lx).
        r = fail( |ERROR: { lx->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD status_text.
    r = SWITCH #( is_issue-status
                  WHEN c_done   THEN `DONE`
                  WHEN c_tested THEN `TESTED`
                  WHEN c_failed THEN `ERROR`
                  WHEN c_hint   THEN `HINT`
                  WHEN c_ok     THEN `OK`
                  WHEN c_warn   THEN `WARNING`
                  WHEN c_green OR c_yellow OR c_red THEN `SUMMARY`
                  ELSE `OPEN` ).
  ENDMETHOD.


  METHOD is_error.
    " explicit: the status a failed repair got (FAIL( ), unit tests, ATC); never read from the text
    r = xsdbool( is_issue-status = c_failed ).
  ENDMETHOD.


  METHOD fail.
    " a repair failed: FIX( ) reads MV_FAILED, never the result text (a repository or object name
    " may contain "error", e.g. error-center); the text keeps its ERROR prefix for the reader
    mv_failed = abap_true.
    r = i_text.
  ENDMETHOD.


  METHOD save.
    " findings for callers (SUBMIT ... AND RETURN, e.g. from a test) - also without run log
    EXPORT issues = mt_issues TO MEMORY ID c_memory.

    " run log (tables ZAIK_RUN, ZAIK_RUN_ITEM of the kit's package): optional - as a single source the
    " report also runs without them, so no static reference. One row per run, one item per finding
    DATA lr_head  TYPE REF TO data.
    DATA lr_items TYPE REF TO data.
    DATA lv_name  TYPE btcjob.
    DATA lv_count TYPE btcjobcnt.
    FIELD-SYMBOLS <ls_head>  TYPE any.
    FIELD-SYMBOLS <lt_items> TYPE STANDARD TABLE.

    SELECT COUNT(*) FROM dd02l
      WHERE ( tabname = @c_run_tab OR tabname = @c_item_tab ) AND as4local = 'A'
      INTO @DATA(lv_tables).
    CHECK lv_tables = 2.
    TRY.
        CREATE DATA lr_head TYPE (c_run_tab).
        CREATE DATA lr_items TYPE STANDARD TABLE OF (c_item_tab).
        IF mv_run_id IS INITIAL.
          mv_run_id = cl_system_uuid=>create_uuid_x16_static( ).
        ENDIF.
      CATCH cx_sy_create_data_error cx_uuid_error.
        RETURN.
    ENDTRY.
    ASSIGN lr_head->* TO <ls_head>.
    ASSIGN lr_items->* TO <lt_items>.
    IF sy-batch = abap_true.
      CALL FUNCTION 'GET_JOB_RUNTIME_INFO'
        IMPORTING
          jobname  = lv_name
          jobcount = lv_count
        EXCEPTIONS
          OTHERS   = 1.
    ENDIF.
    GET TIME STAMP FIELD DATA(lv_end).
    DATA lv_summary TYPE ty_issue-info.
    lv_summary = VALUE #( mt_issues[ category = 'SUMMARY' ]-info OPTIONAL ).
    DATA(ls_run) = VALUE ty_run( run_id      = mv_run_id
                                 parent_id   = p_parent
                                 system_id   = sy-sysid
                                 repo_url    = COND #( WHEN p_kitonl = abap_true THEN kit_url( ) ELSE p_url )
                                 run_mode    = COND #( WHEN p_kitonl = abap_true THEN 'KIT_UPDATE'
                                                       WHEN p_uninst = abap_true THEN 'UNINSTALL' ELSE 'INSTALL' )
                                 stage       = COND #( WHEN p_lpusr = abap_true THEN 'USR'
                                                       WHEN p_lpbas = abap_true THEN 'BAS' ELSE 'DEV' )
                                 test_run    = p_test
                                 started_at  = mv_started
                                 finished_at = lv_end
                                 verdict     = mv_light
                                 errors      = mv_errors
                                 warnings    = mv_warnings
                                 open_steps  = mv_open
                                 summary     = lv_summary
                                 run_user    = sy-uname
                                 job_name    = lv_name
                                 job_count   = lv_count
                                 trkorr      = p_trkorr ).
    MOVE-CORRESPONDING ls_run TO <ls_head>.
    " single abapGit messages already moved out of the list are saved as well (after the findings)
    DATA(lt_all) = mt_issues.
    APPEND LINES OF mt_log_details TO lt_all.
    LOOP AT lt_all INTO DATA(ls_issue).
      DATA(lv_line) = sy-tabix.
      APPEND INITIAL LINE TO <lt_items> ASSIGNING FIELD-SYMBOL(<ls_item>).
      DATA(ls_item) = VALUE ty_run_item( run_id   = mv_run_id
                                         line_no  = lv_line
                                         prio     = ls_issue-prio
                                         status   = status_text( ls_issue )
                                         kind     = ls_issue-kind
                                         category = ls_issue-category
                                         object   = ls_issue-object
                                         obj_name = ls_issue-obj_name
                                         devclass = ls_issue-devclass
                                         info     = ls_issue-info
                                         action   = ls_issue-action
                                         result_text = ls_issue-result
                                         risk     = ls_issue-risk ).
      MOVE-CORRESPONDING ls_item TO <ls_item>.
    ENDLOOP.
    TRY.
        " a click on a row saves the run again: same run, new state
        DELETE FROM (c_item_tab) WHERE run_id = @mv_run_id.
        DELETE FROM (c_run_tab) WHERE run_id = @mv_run_id.
        INSERT (c_run_tab) FROM @<ls_head>.
        INSERT (c_item_tab) FROM TABLE @<lt_items>.
        COMMIT WORK.
      CATCH cx_sy_dynamic_osql_error.
        ROLLBACK WORK.
    ENDTRY.
  ENDMETHOD.


  METHOD last_message.
    MESSAGE ID sy-msgid TYPE 'S' NUMBER sy-msgno
      WITH sy-msgv1 sy-msgv2 sy-msgv3 sy-msgv4 INTO r.
  ENDMETHOD.


  METHOD fill_rows.
    " same order as MT_ISSUES (the click event addresses MT_ISSUES by row index);
    " colors: summary by its traffic light, errors red, open steps yellow, executed steps green
    CLEAR mt_rows.
    LOOP AT mt_issues INTO DATA(ls_issue).
      APPEND INITIAL LINE TO mt_rows ASSIGNING FIELD-SYMBOL(<ls_row>).
      <ls_row> = CORRESPONDING #( ls_issue ).
      DATA(ls_color) = VALUE lvc_s_colo( ).
      IF ls_issue-category = 'SUMMARY'.
        ls_color = VALUE #( col = SWITCH #( ls_issue-status WHEN c_red    THEN col_negative
                                                            WHEN c_yellow THEN col_total
                                                            ELSE col_positive )
                            int = 1 ).
      ELSEIF is_error( ls_issue ) = abap_true OR ls_issue-prio = 0.
        ls_color = VALUE #( col = col_negative ).
      ELSEIF ls_issue-status = c_open OR ls_issue-status = c_warn OR ls_issue-result CS 'GO NEEDED'.
        ls_color = VALUE #( col = col_total ).
      ELSEIF ls_issue-status = c_done.
        ls_color = VALUE #( col = col_positive ).
      ENDIF.
      IF ls_color IS NOT INITIAL.
        <ls_row>-t_color = VALUE #( ( color = ls_color ) ).
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD display.
    " the result list may stay open for long: other runs may start meanwhile (a click locks again)
    unlock_run( ).
    move_log_details( ).
    fill_rows( ).
    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = mo_alv
                                CHANGING  t_table      = mt_rows ).
      CATCH cx_salv_msg.
        RETURN.
    ENDTRY.

    mo_alv->get_functions( )->set_all( abap_true ).
    " the verdict first: all fine (green), steps open (yellow) or errors (red) - details in the summary row
    mo_alv->get_display_settings( )->set_list_header(
      |ABAP Installation Kit - { mv_verdict }|
   && COND string( WHEN mv_executed = abap_true THEN ` (steps executed)` )
   && | - { lines( mt_issues ) } row(s)| ).
    mo_alv->get_display_settings( )->set_striped_pattern( abap_true ).

    DATA(lo_columns) = mo_alv->get_columns( ).
    lo_columns->set_optimize( abap_true ).
    TRY.
        lo_columns->set_color_column( 'T_COLOR' ).
      CATCH cx_salv_data_error.
    ENDTRY.
    TRY.
        DATA(lo_status) = CAST cl_salv_column_table( lo_columns->get_column( 'STATUS' ) ).
        lo_status->set_icon( abap_true ).
        lo_status->set_long_text( 'Status' ).
        CAST cl_salv_column_table( lo_columns->get_column( 'PRIO' ) )->set_long_text( 'Prio' ).
        CAST cl_salv_column_table( lo_columns->get_column( 'KIND' ) )->set_long_text( 'Kind' ).
        CAST cl_salv_column_table( lo_columns->get_column( 'CATEGORY' ) )->set_long_text( 'Category' ).
        CAST cl_salv_column_table( lo_columns->get_column( 'INFO' ) )->set_long_text( 'Finding' ).
        CAST cl_salv_column_table( lo_columns->get_column( 'RESULT' ) )->set_long_text( 'Result' ).
        CAST cl_salv_column_table( lo_columns->get_column( 'RISK' ) )->set_long_text( 'Risk' ).
        CAST cl_salv_column_table( lo_columns->get_column( 'EXPLAIN' ) )->set_long_text( 'Explanation (effect, transport)' ).
        DATA(lo_action) = CAST cl_salv_column_table( lo_columns->get_column( 'ACTION' ) ).
        lo_action->set_long_text( 'Action (click)' ).
        lo_action->set_cell_type( if_salv_c_cell_type=>hotspot ).
      CATCH cx_salv_not_found.
    ENDTRY.

    TRY.
        mo_alv->get_sorts( )->add_sort( columnname = 'PRIO' ).
        mo_alv->get_sorts( )->add_sort( columnname = 'KIND' ).
        mo_alv->get_sorts( )->add_sort( columnname = 'CATEGORY' ).
      CATCH cx_salv_not_found cx_salv_existing cx_salv_data_error.
    ENDTRY.
    SET HANDLER on_link_click FOR mo_alv->get_event( ).
    SET HANDLER on_double_click FOR mo_alv->get_event( ).
    mo_alv->display( ).
  ENDMETHOD.


  METHOD move_log_details.
    " single abapGit messages leave the list (saved with the run, shown by a double-click on the
    " summary row); the list addresses MT_ISSUES by row index, so this runs before FILL_ROWS
    LOOP AT mt_issues INTO DATA(ls_detail) WHERE category = 'LOG_DETAIL'.
      APPEND ls_detail TO mt_log_details.
    ENDLOOP.
    DELETE mt_issues WHERE category = 'LOG_DETAIL'.
  ENDMETHOD.


  METHOD on_double_click.
    " summary row of abapGit messages (PULL_LOG, UNINST_LOG): the single messages in a popup
    TYPES: BEGIN OF ty_msg,
             message TYPE c LENGTH 255,
           END OF ty_msg.
    DATA lt_msg TYPE STANDARD TABLE OF ty_msg WITH EMPTY KEY.
    DATA lo_popup TYPE REF TO cl_salv_table.
    ASSIGN mt_issues[ row ] TO FIELD-SYMBOL(<ls_issue>).
    IF sy-subrc <> 0 OR ( <ls_issue>-category <> 'PULL_LOG' AND <ls_issue>-category <> 'UNINST_LOG' ).
      RETURN.
    ENDIF.
    LOOP AT mt_log_details INTO DATA(ls_detail) WHERE obj_name = <ls_issue>-obj_name.
      APPEND VALUE #( message = ls_detail-info ) TO lt_msg.
    ENDLOOP.
    IF lt_msg IS INITIAL.
      MESSAGE 'No single abapGit messages for this row' TYPE 'S'.
      RETURN.
    ENDIF.
    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = lo_popup
                                CHANGING  t_table      = lt_msg ).
        lo_popup->set_screen_popup( start_column = 5 end_column = 170 start_line = 3 end_line = 25 ).
        lo_popup->get_display_settings( )->set_list_header( |abapGit messages - { <ls_issue>-obj_name }| ).
        lo_popup->get_columns( )->set_optimize( abap_true ).
        lo_popup->display( ).
      CATCH cx_salv_msg.
        RETURN.
    ENDTRY.
  ENDMETHOD.


  METHOD on_link_click.
    DATA lv_answer TYPE c LENGTH 1.

    ASSIGN mt_issues[ row ] TO FIELD-SYMBOL(<issue>).
    IF sy-subrc <> 0 OR column <> 'ACTION' OR <issue>-action IS INITIAL OR <issue>-status = c_done.
      RETURN.
    ENDIF.

    " test run first, then confirm
    DATA(ls_test) = <issue>.
    fix( EXPORTING i_test = abap_true CHANGING cs_issue = ls_test ).

    DATA(lv_question) = |{ COND string( WHEN <issue>-risk = 'CRITICAL' THEN `CRITICAL (see EXPLAIN) - ` ) }| &&
                        |{ <issue>-action }: { <issue>-object } { <issue>-obj_name }? Test run: { ls_test-result }|.
    CALL FUNCTION 'POPUP_TO_CONFIRM'
      EXPORTING
        titlebar              = 'ABAP Installation Kit'
        text_question         = lv_question
        text_button_1         = 'Execute'
        text_button_2         = 'Cancel'
        display_cancel_button = abap_false
      IMPORTING
        answer                = lv_answer
      EXCEPTIONS
        OTHERS                = 1.
    IF sy-subrc <> 0 OR lv_answer <> '1'.
      RETURN.
    ENDIF.

    " another run started while the list was open: it would disturb this step
    DATA(lv_holder) = lock_run( ).
    IF lv_holder IS NOT INITIAL.
      MESSAGE |Another run of { c_kit } is active ({ lv_holder }) - try again when it has ended| TYPE 'I'.
      RETURN.
    ENDIF.
    " the confirmation is the explicit go for this category
    IF may_execute( <issue>-category ) = abap_false.
      APPEND VALUE #( sign = 'I' option = 'EQ' low = <issue>-category ) TO mr_go.
    ENDIF.
    fix( EXPORTING i_test = abap_false CHANGING cs_issue = <issue> ).
    COMMIT WORK.
    " messages of this step: out of the list like the others (appended, so row indexes stay valid)
    move_log_details( ).
    save( ).
    unlock_run( ).
    fill_rows( ).
    mo_alv->refresh( ).
  ENDMETHOD.


  METHOD lock_run.
    " two runs at once disturb each other (one pulls objects the other purges): generic lock E_TABLE
    " on the report name, cross-client like the repository. _SCOPE 1: the lock belongs to this
    " program, the many COMMIT WORK of a run keep it; released before the result list, at the end
    " of the run or with the program. Re-entrant for the same session (a caller running the kit twice)
    CALL FUNCTION 'ENQUEUE_E_TABLE'
      EXPORTING
        mode_rstable   = 'E'
        tabname        = CONV tabname( c_kit )
        _scope         = '1'
      EXCEPTIONS
        foreign_lock   = 1
        system_failure = 2
        OTHERS         = 3.
    r = SWITCH #( sy-subrc WHEN 0 THEN ``
                           WHEN 1 THEN |user { sy-msgv1 }|
                           ELSE |lock server not reached, rc { sy-subrc }| ).
  ENDMETHOD.


  METHOD unlock_run.
    CALL FUNCTION 'DEQUEUE_E_TABLE'
      EXPORTING
        mode_rstable = 'E'
        tabname      = CONV tabname( c_kit )
        _scope       = '1'.
  ENDMETHOD.

ENDCLASS.


INITIALIZATION.
  lcl_kit=>set_texts( ).

AT SELECTION-SCREEN OUTPUT.
  " defaults from the installation descriptor, only the fields of the chosen mode
  lcl_kit=>screen_output( ).

AT SELECTION-SCREEN.
  lcl_kit=>screen_check( ).

" F1: what happens, critical, reversible, transported
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_inst.
  lcl_kit=>show_help( 'P_INST' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_uninst.
  lcl_kit=>show_help( 'P_UNINST' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_url.
  lcl_kit=>show_help( 'P_URL' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_all.
  lcl_kit=>show_help( 'P_ALL' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_trkorr.
  lcl_kit=>show_help( 'P_TRKORR' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_test.
  lcl_kit=>show_help( 'P_TEST' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_force.
  lcl_kit=>show_help( 'P_FORCE' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_gitdst.
  lcl_kit=>show_help( 'P_GITDST' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_lpdev.
  lcl_kit=>show_help( 'P_LPDEV' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_lpbas.
  lcl_kit=>show_help( 'P_LPBAS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_lpusr.
  lcl_kit=>show_help( 'P_LPUSR' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r1.
  lcl_kit=>show_help( 'P_REPOS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r2.
  lcl_kit=>show_help( 'P_REPOS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r3.
  lcl_kit=>show_help( 'P_REPOS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r4.
  lcl_kit=>show_help( 'P_REPOS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r5.
  lcl_kit=>show_help( 'P_REPOS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r6.
  lcl_kit=>show_help( 'P_REPOS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r7.
  lcl_kit=>show_help( 'P_REPOS' ).
AT SELECTION-SCREEN ON HELP-REQUEST FOR p_r8.
  lcl_kit=>show_help( 'P_REPOS' ).

START-OF-SELECTION.
  DATA(go_kit) = NEW lcl_kit( ).
  go_kit->run( ).
  go_kit->unlock_run( ).