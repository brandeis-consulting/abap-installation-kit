*&---------------------------------------------------------------------*
*& Report ZAIK_REGRESSION_JOB
*&---------------------------------------------------------------------*
*& ABAP Installation Kit - regression job
*& https://github.com/brandeis-consulting/abap-installation-kit
*&
*& Rebuilds a project from GitHub at fixed times of the day: uninstall
*& everything, then install everything again (incl. the optional
*& repositories, unit tests and ATC of the installer), so that every push
*& is tested on a clean system - also pushes from elsewhere. Data of the
*& project (e.g. test data) is lost on purpose. Usable for any project
*& the installer ZAIK_INSTALL_AND_REPAIR can install (P_URL).
*&
*& Dialog (F8):
*&  P_SCHED  plans one periodic background job per time of day (P_TIMES
*&           in time zone P_TZ, e.g. 0600,1800 Europe/Berlin = CET), period
*&           one day; jobs of the same name that are planned replace
*&  P_ONCE   starts one run now as background job
*&  P_UNPLAN deletes the planned jobs of P_URL
*& Job name: ZAIK_REG_<repository>_<HHMM>, running under the user who
*& plans it. Every job has two steps:
*&  1 ZAIK_INSTALL_AND_REPAIR with P_KITONL: pulls the local package
*&    $ZAIK (app deployer, this report, run log) from GitHub. This report
*&    is not running then, so it is never overwritten while it runs.
*&  2 this report: (a) a periodic job whose next start no longer fits
*&    P_TIMES in P_TZ (daylight saving time changed) is planned again;
*&    (b) the installer ZAIK_INSTALL_AND_REPAIR is replaced by the version
*&    on GitHub (installer/zaik_install_and_repair.abap, branch main) if
*&    it differs - it is not running then either; (c) installer with
*&    P_UNINST (all repositories), (d) installer install (all
*&    repositories, Fiori stage P_LPDEV/P_LPBAS/P_LPUSR) - also when (c)
*&    failed; (e) one row RUN_MODE = REGRESSION in table ZAIK_RUN with the
*&    worst verdict of (c) and (d), their rows point to it (PARENT_ID);
*&    (f) runs older than P_KEEP days are deleted. Verdict red: the job
*&    ends with an error message (SM37: cancelled).
*&
*& Critical steps (uninstall, TADIR flags, ...) need an explicit go:
*& S_GO, default * = every category the installer calls critical (read
*& its column EXPLAIN in a test run first). Changes of packages that
*& record changes go into request P_TRKORR - one request for all runs,
*& never release it.
*&
*& Read the result: SELECT FROM zaik_run WHERE run_mode = 'REGRESSION'
*& (VERDICT G/Y/R), rows of the installer runs: ZAIK_RUN with PARENT_ID,
*& their findings: ZAIK_RUN_ITEM.
*&---------------------------------------------------------------------*
REPORT zaik_regression_job.

DATA gv_category TYPE c LENGTH 14.
DATA gv_repo     TYPE c LENGTH 40.

SELECTION-SCREEN BEGIN OF BLOCK b0 WITH FRAME TITLE t_b00.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_url FOR FIELD p_url.
    PARAMETERS p_url TYPE c LENGTH 132 VISIBLE LENGTH 45 LOWER CASE
                     DEFAULT 'https://github.com/brandeis-consulting/abap-prc'.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_trkorr FOR FIELD p_trkorr.
    PARAMETERS p_trkorr TYPE trkorr.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_times FOR FIELD p_times.
    PARAMETERS p_times TYPE c LENGTH 40 DEFAULT '0600,1800'.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_tz FOR FIELD p_tz.
    PARAMETERS p_tz TYPE tznzone DEFAULT 'CET'.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) t_keep FOR FIELD p_keep.
    PARAMETERS p_keep TYPE i DEFAULT 60.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b0.

SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE t_b01.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_lpdev RADIOBUTTON GROUP lp.
    SELECTION-SCREEN COMMENT 3(60) t_lpdev FOR FIELD p_lpdev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_lpbas RADIOBUTTON GROUP lp.
    SELECTION-SCREEN COMMENT 3(60) t_lpbas FOR FIELD p_lpbas.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_lpusr RADIOBUTTON GROUP lp DEFAULT 'X'.
    SELECTION-SCREEN COMMENT 3(60) t_lpusr FOR FIELD p_lpusr.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b1.

SELECTION-SCREEN BEGIN OF BLOCK b2 WITH FRAME TITLE t_b02.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_sched RADIOBUTTON GROUP act DEFAULT 'X'.
    SELECTION-SCREEN COMMENT 3(60) t_sched FOR FIELD p_sched.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_once RADIOBUTTON GROUP act.
    SELECTION-SCREEN COMMENT 3(60) t_once FOR FIELD p_once.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_unplan RADIOBUTTON GROUP act.
    SELECTION-SCREEN COMMENT 3(60) t_unplan FOR FIELD p_unplan.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK b2.

" go for the critical categories of the installer (default: all of them) and the repositories
" (default: all, incl. optional ones)
SELECT-OPTIONS s_go FOR gv_category NO INTERVALS DEFAULT '*' OPTION CP.
SELECT-OPTIONS s_repo FOR gv_repo NO INTERVALS LOWER CASE DEFAULT '*' OPTION CP.
" source of the installer (raw URL; '-' = do not update the installer)
PARAMETERS p_kitsrc TYPE string NO-DISPLAY.


CLASS lcl_job DEFINITION FINAL.
  PUBLIC SECTION.
    CONSTANTS: c_kit     TYPE progname VALUE 'ZAIK_INSTALL_AND_REPAIR',
               c_kit_src TYPE string VALUE
                 `https://raw.githubusercontent.com/brandeis-consulting/abap-installation-kit/main/installer/zaik_install_and_repair.abap`,
               c_me      TYPE progname VALUE 'ZAIK_REGRESSION_JOB'.
    CLASS-METHODS set_texts.
    METHODS dialog.
    METHODS execute.

  PRIVATE SECTION.
    TYPES tt_line TYPE STANDARD TABLE OF char255 WITH EMPTY KEY.
    TYPES: BEGIN OF ty_slot,
             hhmm TYPE c LENGTH 4,
             date TYPE d,          " next start in system time
             time TYPE t,
           END OF ty_slot,
           tt_slot TYPE STANDARD TABLE OF ty_slot WITH EMPTY KEY.

    DATA mv_run_id   TYPE sysuuid_x16.
    DATA mt_messages TYPE string_table.

    METHODS repo_short RETURNING VALUE(r) TYPE string.
    METHODS job_name IMPORTING i_hhmm TYPE csequence RETURNING VALUE(r) TYPE btcjob.
    METHODS slots RETURNING VALUE(rt) TYPE tt_slot.
    METHODS system_zone RETURNING VALUE(r) TYPE tznzone.
    METHODS plan IMPORTING i_name TYPE btcjob i_date TYPE d OPTIONAL i_time TYPE t OPTIONAL
                           i_periodic TYPE abap_bool
                 RETURNING VALUE(r) TYPE string.
    METHODS unplan IMPORTING i_name TYPE btcjob RETURNING VALUE(r) TYPE i.
    METHODS fix_next_start.
    METHODS update_kit.
    METHODS run_kit IMPORTING i_uninstall TYPE abap_bool.
    METHODS log IMPORTING i_text TYPE csequence.
ENDCLASS.


CLASS lcl_job IMPLEMENTATION.

  METHOD set_texts.
    t_b00    = 'Project'.
    t_url    = 'Entry repository (GitHub)'.
    t_trkorr = 'Record changes in request'.
    t_times  = 'Times of day (HHMM,HHMM)'.
    t_tz     = 'Time zone of the times'.
    t_keep   = 'Keep runs (days)'.
    t_b01    = 'Fiori apps: deploy up to step'.
    t_lpdev  = 'Developer: catalog, launchpad app, SU24 values'.
    t_lpbas  = '... and Basis: role, business catalog'.
    t_lpusr  = '... and My user: assign the role to the job user'.
    t_b02    = 'Action'.
    t_sched  = 'Plan periodic jobs (replaces planned ones)'.
    t_once   = 'Run once now in background'.
    t_unplan = 'Delete planned jobs'.
  ENDMETHOD.


  METHOD repo_short.
    " last part of the repository URL, e.g. ABAP-PRC
    DATA(lv_url) = to_upper( condense( CONV string( p_url ) ) ).
    SHIFT lv_url RIGHT DELETING TRAILING '/'.
    lv_url = condense( lv_url ).
    REPLACE REGEX `\.GIT$` IN lv_url WITH ``.
    SPLIT lv_url AT '/' INTO TABLE DATA(lt_part).
    r = VALUE #( lt_part[ lines( lt_part ) ] OPTIONAL ).
    r = substring( val = r len = nmin( val1 = strlen( r ) val2 = 18 ) ).
  ENDMETHOD.


  METHOD job_name.
    r = |ZAIK_REG_{ repo_short( ) }_{ i_hhmm }|.
  ENDMETHOD.


  METHOD system_zone.
    SELECT SINGLE tzonesys FROM ttzcu INTO @r.
    IF r IS INITIAL.
      r = sy-zonlo.
    ENDIF.
  ENDMETHOD.


  METHOD slots.
    " every time of P_TIMES: next start after now, converted from P_TZ into system time - the
    " conversion follows the daylight saving rules of P_TZ
    GET TIME STAMP FIELD DATA(lv_now).
    DATA(lv_sys_zone) = system_zone( ).
    DATA(lv_times) = condense( CONV string( p_times ) ).
    SPLIT lv_times AT ',' INTO TABLE DATA(lt_times).
    LOOP AT lt_times INTO DATA(lv_hhmm).
      lv_hhmm = condense( lv_hhmm ).
      CHECK strlen( lv_hhmm ) = 4 AND lv_hhmm CO '0123456789'.
      CONVERT TIME STAMP lv_now TIME ZONE p_tz INTO DATE DATA(lv_local_date).
      DATA(lv_time) = CONV t( |{ lv_hhmm }00| ).
      DO 3 TIMES.
        DATA lv_ts TYPE timestamp.
        CONVERT DATE lv_local_date TIME lv_time INTO TIME STAMP lv_ts TIME ZONE p_tz.
        IF lv_ts > lv_now.
          EXIT.
        ENDIF.
        lv_local_date += 1.
      ENDDO.
      DATA(ls_slot) = VALUE ty_slot( hhmm = lv_hhmm ).
      CONVERT TIME STAMP lv_ts TIME ZONE lv_sys_zone INTO DATE ls_slot-date TIME ls_slot-time.
      APPEND ls_slot TO rt.
    ENDLOOP.
  ENDMETHOD.


  METHOD dialog.
    IF p_unplan = abap_true.
      DATA(lv_count) = 0.
      LOOP AT slots( ) INTO DATA(ls_slot).
        lv_count += unplan( job_name( ls_slot-hhmm ) ).
      ENDLOOP.
      MESSAGE |{ lv_count } planned job(s) deleted| TYPE 'S'.
      RETURN.
    ENDIF.
    IF p_trkorr IS INITIAL.
      MESSAGE `Enter a request: packages that record changes need one (never release it)` TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.
    IF p_once = abap_true.
      MESSAGE plan( i_name = job_name( 'ONCE' ) i_periodic = abap_false ) TYPE 'S'.
      RETURN.
    ENDIF.
    DATA(lt_slots) = slots( ).
    IF lt_slots IS INITIAL.
      MESSAGE `Times of day: HHMM separated by commas, e.g. 0600,1800` TYPE 'S' DISPLAY LIKE 'E'.
      RETURN.
    ENDIF.
    DATA(lv_text) = ``.
    LOOP AT lt_slots INTO ls_slot.
      DATA(lv_name) = job_name( ls_slot-hhmm ).
      unplan( lv_name ).
      lv_text = |{ lv_text } { plan( i_name = lv_name i_date = ls_slot-date i_time = ls_slot-time i_periodic = abap_true ) }|.
    ENDLOOP.
    MESSAGE condense( lv_text ) TYPE 'S'.
  ENDMETHOD.


  METHOD unplan.
    " planned (P) and released (S) jobs of this name; running ones stay
    SELECT jobname, jobcount FROM tbtco
      WHERE jobname = @i_name AND ( status = 'P' OR status = 'S' )
      INTO TABLE @DATA(lt_jobs).
    LOOP AT lt_jobs INTO DATA(ls_job).
      CALL FUNCTION 'BP_JOB_DELETE'
        EXPORTING
          jobcount                 = ls_job-jobcount
          jobname                  = ls_job-jobname
          forcedmode               = abap_true
        EXCEPTIONS
          OTHERS                   = 1.
      IF sy-subrc = 0.
        r += 1.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD plan.
    " two steps: 1 the installer pulls $ZAIK, 2 this report (fresh from $ZAIK) does the run
    DATA lv_count TYPE btcjobcnt.
    CALL FUNCTION 'JOB_OPEN'
      EXPORTING
        jobname          = i_name
      IMPORTING
        jobcount         = lv_count
      EXCEPTIONS
        OTHERS           = 1.
    IF sy-subrc <> 0.
      r = |{ i_name }: JOB_OPEN failed (rc { sy-subrc })|.
      RETURN.
    ENDIF.
    SUBMIT (c_kit) WITH p_kitonl = abap_true
                   WITH p_kitchk  = abap_false
                   WITH p_test    = abap_false
                   WITH p_nodisp  = abap_true
                   VIA JOB i_name NUMBER lv_count
                   AND RETURN.
    SUBMIT (c_me) WITH p_url    = p_url
                  WITH p_trkorr = p_trkorr
                  WITH p_times  = p_times
                  WITH p_tz     = p_tz
                  WITH p_keep   = p_keep
                  WITH p_lpdev  = p_lpdev
                  WITH p_lpbas  = p_lpbas
                  WITH p_lpusr  = p_lpusr
                  WITH s_go     IN s_go
                  WITH s_repo   IN s_repo
                  WITH p_kitsrc = p_kitsrc
                  VIA JOB i_name NUMBER lv_count
                  AND RETURN.
    IF i_periodic = abap_true.
      CALL FUNCTION 'JOB_CLOSE'
        EXPORTING
          jobcount  = lv_count
          jobname   = i_name
          sdlstrtdt = i_date
          sdlstrttm = i_time
          prddays   = 1
        EXCEPTIONS
          OTHERS    = 1.
    ELSE.
      CALL FUNCTION 'JOB_CLOSE'
        EXPORTING
          jobcount  = lv_count
          jobname   = i_name
          strtimmed = abap_true
        EXCEPTIONS
          OTHERS    = 1.
    ENDIF.
    r = COND #( WHEN sy-subrc <> 0 THEN |{ i_name }: JOB_CLOSE failed (rc { sy-subrc })|
                WHEN i_periodic = abap_true THEN |{ i_name } daily from { i_date DATE = ISO } { i_time TIME = ISO }|
                ELSE |{ i_name } started| ).
  ENDMETHOD.


  METHOD fix_next_start.
    " a periodic job plans its next instance when it starts - one day later in system time. After a
    " change of daylight saving time in P_TZ that instance is an hour off: plan it again
    DATA lv_name  TYPE btcjob.
    DATA lv_count TYPE btcjobcnt.
    CALL FUNCTION 'GET_JOB_RUNTIME_INFO'
      IMPORTING
        jobname         = lv_name
        jobcount        = lv_count
      EXCEPTIONS
        OTHERS          = 1.
    CHECK sy-subrc = 0 AND lv_name IS NOT INITIAL.
    DATA(lv_hhmm) = substring_after( val = lv_name sub = |ZAIK_REG_{ repo_short( ) }_| ).
    CHECK lv_hhmm CO '0123456789' AND strlen( lv_hhmm ) = 4.
    DATA(lt_slots) = slots( ).
    READ TABLE lt_slots INTO DATA(ls_slot) WITH KEY hhmm = lv_hhmm.
    CHECK sy-subrc = 0.
    SELECT jobcount, sdlstrtdt, sdlstrttm FROM tbtco
      WHERE jobname = @lv_name AND status = 'S' AND jobcount <> @lv_count
      INTO TABLE @DATA(lt_next).
    IF lt_next IS INITIAL.
      log( |Next start: no released instance of { lv_name } found - planned again| ).
    ELSEIF lines( lt_next ) = 1 AND lt_next[ 1 ]-sdlstrtdt = ls_slot-date AND lt_next[ 1 ]-sdlstrttm = ls_slot-time.
      RETURN.
    ENDIF.
    unplan( lv_name ).
    log( |Next start: { plan( i_name = lv_name i_date = ls_slot-date i_time = ls_slot-time i_periodic = abap_true ) }| ).
  ENDMETHOD.


  METHOD update_kit.
    " the installer is a single report outside $ZAIK (copied by hand the first time): replaced by
    " the version on GitHub while it does not run
    CHECK p_kitsrc <> `-`.
    DATA lo_client TYPE REF TO if_http_client.
    DATA lv_message TYPE string.
    GET TIME STAMP FIELD DATA(lv_now).
    DATA(lv_url) = COND string( WHEN p_kitsrc IS NOT INITIAL THEN p_kitsrc ELSE c_kit_src ).
    lv_url = |{ lv_url }{ COND string( WHEN lv_url CS '?' THEN `&` ELSE `?` ) }t={ lv_now }|.
    cl_http_client=>create_by_url( EXPORTING url = lv_url IMPORTING client = lo_client EXCEPTIONS OTHERS = 1 ).
    IF sy-subrc <> 0.
      log( |Installer not updated: no HTTP client for { lv_url }| ).
      RETURN.
    ENDIF.
    lo_client->request->set_header_field( name = 'Cache-Control' value = 'no-cache' ).
    lo_client->send( EXCEPTIONS OTHERS = 1 ).
    IF sy-subrc = 0.
      lo_client->receive( EXCEPTIONS OTHERS = 1 ).
    ENDIF.
    IF sy-subrc <> 0.
      lo_client->get_last_error( IMPORTING message = lv_message ).
      lo_client->close( EXCEPTIONS OTHERS = 1 ).
      log( |Installer not updated: { lv_message } - the installed version runs| ).
      RETURN.
    ENDIF.
    lo_client->response->get_status( IMPORTING code = DATA(lv_code) ).
    DATA(lv_source) = lo_client->response->get_cdata( ).
    lo_client->close( EXCEPTIONS OTHERS = 1 ).
    IF lv_code <> 200 OR lv_source IS INITIAL.
      log( |Installer not updated: HTTP { lv_code } for { lv_url } - the installed version runs| ).
      RETURN.
    ENDIF.
    REPLACE ALL OCCURRENCES OF cl_abap_char_utilities=>cr_lf IN lv_source WITH cl_abap_char_utilities=>newline.
    SPLIT lv_source AT cl_abap_char_utilities=>newline INTO TABLE DATA(lt_split).
    DATA(lt_new) = VALUE tt_line( FOR lv_line IN lt_split ( CONV #( lv_line ) ) ).
    WHILE lt_new IS NOT INITIAL AND lt_new[ lines( lt_new ) ] IS INITIAL.
      DELETE lt_new INDEX lines( lt_new ).
    ENDWHILE.
    DATA lt_old TYPE tt_line.
    READ REPORT c_kit INTO lt_old.
    IF sy-subrc <> 0.
      log( |Installer { c_kit } missing: copy installer/zaik_install_and_repair.abap into the system once| ).
      RETURN.
    ENDIF.
    WHILE lt_old IS NOT INITIAL AND lt_old[ lines( lt_old ) ] IS INITIAL.
      DELETE lt_old INDEX lines( lt_old ).
    ENDWHILE.
    IF lt_old = lt_new.
      RETURN.
    ENDIF.
    DATA lv_error TYPE string.
    DATA lv_row   TYPE i.
    DATA lv_word  TYPE string.
    DATA(ls_dir) = VALUE trdir( name = c_kit subc = '1' fixpt = abap_true uccheck = abap_true ).
    SYNTAX-CHECK FOR lt_new MESSAGE lv_error LINE lv_row WORD lv_word DIRECTORY ENTRY ls_dir.
    IF sy-subrc <> 0.
      log( |Installer not updated: version on GitHub has a syntax error in line { lv_row }: { lv_error }| ).
      RETURN.
    ENDIF.
    INSERT REPORT c_kit FROM lt_new PROGRAM TYPE '1' FIXED-POINT ARITHMETIC abap_true.
    IF sy-subrc <> 0.
      log( |Installer not updated: INSERT REPORT rc { sy-subrc }| ).
      RETURN.
    ENDIF.
    COMMIT WORK.
    log( |Installer { c_kit } updated from GitHub ({ lines( lt_new ) } lines)| ).
  ENDMETHOD.


  METHOD run_kit.
    " the installer writes its own row in ZAIK_RUN (PARENT_ID = this run) and its findings
    TRY.
        IF i_uninstall = abap_true.
          SUBMIT (c_kit) WITH p_url    = p_url
                         WITH p_uninst = abap_true
                         WITH p_inst   = abap_false
                         WITH p_trkorr = p_trkorr
                         WITH p_test   = abap_false
                         WITH p_safe   = abap_true
                         WITH s_go     IN s_go
                         WITH s_repo   IN s_repo
                         WITH p_lpdev  = p_lpdev
                         WITH p_lpbas  = p_lpbas
                         WITH p_lpusr  = p_lpusr
                         WITH p_nodisp = abap_true
                         WITH p_kitupd = abap_false
                         WITH p_parent = mv_run_id
                         AND RETURN.
        ELSE.
          SUBMIT (c_kit) WITH p_url    = p_url
                         WITH p_inst   = abap_true
                         WITH p_uninst = abap_false
                         WITH p_trkorr = p_trkorr
                         WITH p_test   = abap_false
                         WITH p_safe   = abap_true
                         WITH s_go     IN s_go
                         WITH s_repo   IN s_repo
                         WITH p_lpdev  = p_lpdev
                         WITH p_lpbas  = p_lpbas
                         WITH p_lpusr  = p_lpusr
                         WITH p_nodisp = abap_true
                         WITH p_kitupd = abap_false
                         WITH p_parent = mv_run_id
                         AND RETURN.
        ENDIF.
      CATCH cx_root INTO DATA(lx_error).
        log( |{ COND string( WHEN i_uninstall = abap_true THEN `Uninstall` ELSE `Install` ) }: { lx_error->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD log.
    APPEND CONV string( i_text ) TO mt_messages.
    MESSAGE CONV string( i_text ) TYPE 'S'.    " job log
  ENDMETHOD.


  METHOD execute.
    GET TIME STAMP FIELD DATA(lv_start).
    TRY.
        mv_run_id = cl_system_uuid=>create_uuid_x16_static( ).
      CATCH cx_uuid_error.
        MESSAGE `No UUID for the run` TYPE 'E'.
    ENDTRY.
    fix_next_start( ).
    update_kit( ).
    run_kit( abap_true ).
    run_kit( abap_false ).

    " verdict: the worst of the installer runs; a missing run is red
    SELECT run_mode, verdict, errors, warnings, open_steps FROM zaik_run
      WHERE parent_id = @mv_run_id
      INTO TABLE @DATA(lt_runs).
    DATA(lv_verdict) = COND char1( WHEN lines( lt_runs ) < 2 THEN 'R' ELSE 'G' ).
    DATA(lv_errors) = 0.
    DATA(lv_warnings) = 0.
    DATA(lv_open) = 0.
    LOOP AT lt_runs INTO DATA(ls_run).
      lv_errors += ls_run-errors.
      lv_warnings += ls_run-warnings.
      lv_open += ls_run-open_steps.
      IF ls_run-verdict = 'R'.
        lv_verdict = 'R'.
      ELSEIF ls_run-verdict = 'Y' AND lv_verdict = 'G'.
        lv_verdict = 'Y'.
      ENDIF.
      APPEND |{ ls_run-run_mode }: { ls_run-verdict }, { ls_run-errors } error(s), { ls_run-warnings } warning(s), | &&
             |{ ls_run-open_steps } open| TO mt_messages.
    ENDLOOP.
    IF lines( lt_runs ) < 2.
      APPEND |{ lines( lt_runs ) } of 2 installer runs logged (dump? see ST22 and the job log)| TO mt_messages.
    ENDIF.

    DATA lv_name  TYPE btcjob.
    DATA lv_count TYPE btcjobcnt.
    CALL FUNCTION 'GET_JOB_RUNTIME_INFO'
      IMPORTING
        jobname  = lv_name
        jobcount = lv_count
      EXCEPTIONS
        OTHERS   = 1.
    GET TIME STAMP FIELD DATA(lv_end).
    DATA(ls_head) = VALUE zaik_run( run_id      = mv_run_id
                                    system_id   = sy-sysid
                                    repo_url    = p_url
                                    run_mode    = 'REGRESSION'
                                    stage       = COND #( WHEN p_lpusr = abap_true THEN 'USR'
                                                          WHEN p_lpbas = abap_true THEN 'BAS' ELSE 'DEV' )
                                    started_at  = lv_start
                                    finished_at = lv_end
                                    verdict     = lv_verdict
                                    errors      = lv_errors
                                    warnings    = lv_warnings
                                    open_steps  = lv_open
                                    summary     = concat_lines_of( table = mt_messages sep = `; ` )
                                    run_user    = sy-uname
                                    job_name    = lv_name
                                    job_count   = lv_count
                                    trkorr      = p_trkorr ).
    INSERT zaik_run FROM @ls_head.

    " clean-up: runs older than P_KEEP days with their rows
    IF p_keep > 0.
      DATA(lv_limit) = cl_abap_tstmp=>subtractsecs( tstmp = CONV timestamp( lv_start ) secs = p_keep * 86400 ).
      SELECT run_id FROM zaik_run WHERE started_at < @lv_limit INTO TABLE @DATA(lt_old).
      IF lt_old IS NOT INITIAL.
        DELETE FROM zaik_run_item WHERE run_id IN ( SELECT run_id FROM zaik_run WHERE started_at < @lv_limit ).
        DELETE FROM zaik_run WHERE started_at < @lv_limit.
      ENDIF.
    ENDIF.
    COMMIT WORK.

    IF lv_verdict = 'R'.
      MESSAGE |Regression run red: { ls_head-summary }| TYPE 'E'.
    ENDIF.
    MESSAGE |Regression run { SWITCH string( lv_verdict WHEN 'G' THEN `green` ELSE `yellow` ) }| TYPE 'S'.
  ENDMETHOD.

ENDCLASS.


INITIALIZATION.
  lcl_job=>set_texts( ).

START-OF-SELECTION.
  IF sy-batch = abap_true.
    NEW lcl_job( )->execute( ).
  ELSE.
    NEW lcl_job( )->dialog( ).
  ENDIF.
