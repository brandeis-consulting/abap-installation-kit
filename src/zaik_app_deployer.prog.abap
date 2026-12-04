REPORT zaik_app_deployer.
*&---------------------------------------------------------------------*
*& ABAP Installation Kit - app deployer
*& https://github.com/brandeis-consulting/abap-installation-kit
*&
*& Deploys one Fiori app (OData V4 service binding) or application job
*& catalog to the launchpad of an ABAP system with SAP's own APIs: what
*& abapGit cannot deliver, and what the role administration usually
*& does by hand. A stand-alone tool for the development system (the
*& installer brings it into the local package $ZAIK; or copy it into
*& $TMP; nothing depends on it) - e.g. in a sandbox or trial system
*& where the developer is the administrator as well.
*&
*& Three steps, chosen by check box (one per run, one after the other,
*& or all in one run). Each step has its own block of input fields; only
*& the fields of the chosen steps are required:
*&  1 Developer  technical launchpad catalog (UIAC, created if missing
*&               with P_NEWCAT), launchpad app (UIAD: target mapping and
*&               tile of semantic object, action, UI5 app, BSP, tile
*&               texts) and SU24 default values (S_START) of the
*&               service binding or job catalog. Package P_FACNAC
*&               (Standard ABAP), recorded in request P_TRKORR.
*&  2 Basis      PFCG role P_ROLE (created if missing with P_NEWROL) with
*&               the technical catalog in the menu, authorizations from
*&               SU24, generated profile - recorded in the customizing
*&               request P_RLTRK (roles have no package). Business
*&               catalog P_BCAT (created if missing with P_NEWBCT) with
*&               references to the tiles and target mappings of the
*&               technical catalog - customizing of this client: no
*&               package, no request, repeat in every client.
*&  3 My user    P_ROLE assigned to P_USER (default: yourself) incl. user
*&               comparison.
*& Uninstall (P_UNINST) reverses the chosen steps (My user, Basis,
*& Developer in this order). Test run (P_TEST, default) first: it only
*& lists what is missing and what would be done. Existing content is
*& never overwritten. Shared fields: service binding or job catalog and
*& the technical catalog (Developer and Basis need it).
*&
*& Authorizations: when the screen is shown, the report checks for every
*& step the authorizations that SAP's APIs check (read from their
*& source). A step without them stays visible, but its check box and
*& fields are locked and a line in its block names what is missing. The
*& APIs check again at run time: their errors are ERROR results (row
*& field FAILED, set explicitly - callers never read the text).
*&  Developer  S_DEVELOP object type UIAC and UIAD in package P_FACNAC,
*&             activity 01 (uninstall: 06) - CL_SUI_TM_CAT_WRITER,
*&             CL_SUI_TM_APP_WRITER / _MODIFIER via
*&             /UI2/CL_AUTH_UTILS; S_DEVELOP object type SUSK, activity
*&             02 (uninstall: 06) - CL_SU2X_API (CL_SU2X_GEN=>
*&             SU2X_AUTHORITY_FOR_APPL)
*&  Basis      S_USER_AGR role P_ROLE, activity 02 (change) and 64
*&             (generate), 01 if the role is created, 21 with P_RLTRK,
*&             uninstall 06 - PRGN_RFC_CREATE_AGR_MULTIPLE,
*&             CL_PFCG_MENU_MODIFY (CL_SPCG_TOOLS=>AUTH_CHECK_SINGLE),
*&             PRGN_AUTO_GENERATE_PROFILE_NEW, PRGN_ACTIVITY_GROUP_DELETE.
*&             Not checked in advance: S_USER_STA / S_USER_VAL for the
*&             menu applications and values (checked per value by
*&             PFCG); the business catalog API (page builder) has no
*&             own AUTHORITY-CHECK.
*&  My user    S_USER_AGR role P_ROLE, activity 22 (assign) and
*&             S_USER_GRP user group of P_USER, activity 22 or 02 (by
*&             customizing) - PRGN_RFC_ADD_USERS /
*&             PRGN_USER_ASSIGNMENT_CHANGE (CL_PRGN_TOOLS)
*&
*& Findings (category - what happens; EXPLAIN in the list says more):
*&  Developer
*&  LP_CATALOG    technical catalog missing: created (CL_SUI_TM_CAT_WRITER)
*&                in P_FACNAC, recorded in P_TRKORR
*&  CAT_MISSING   technical catalog missing and P_NEWCAT off: not created
*&  LP_BROKEN_REF hint: business catalogs reference apps of the catalog
*&                that no longer exist
*&  LP_APP        launchpad app missing: created (CL_SUI_TM_APP_WRITER) in
*&                P_FACNAC with stable IDs (MD5 of catalog, semantic
*&                object, action), recorded in P_TRKORR; UI5 app index
*&                of the BSP recalculated afterwards
*&  SU24_WAITING  hint: the application has no USOBHASH yet (activate the
*&                service binding first)
*&  SU24_MISSING  no SU24 values yet: written (CL_SU2X_API), recorded in
*&                P_TRKORR
*&  SU24_UPDATE   SU24 values of an object of the input differ: written
*&                again from the input; other objects stay
*&  Basis
*&  ROLE_UPDATE   role missing or incomplete (catalog, profile, open
*&                field with an SU24 value now): created / extended (PFCG
*&                APIs) - also a role of other origin -, authorizations
*&                from SU24 merged (no *), profile generated, recorded in
*&                P_RLTRK
*&  ROLE_OPEN     hint: fields without a default value stay open (no *)
*&  ROLE_MISSING  role missing and P_NEWROL off: not created
*&  ROLE_WAITING  hint: the technical catalog does not exist yet
*&  ROLE_FOREIGN  hint: P_ROLE is an SAP role (SAP_*) - never changed
*&  BCAT_UPDATE   business catalog missing or incomplete: references
*&                added (page builder API, local customizing)
*&  BCAT_MISSING  business catalog missing and P_NEWBCT off: not created
*&  BCAT_FOREIGN  hint: business catalog is cross-client - not changed
*&  My user
*&  USER_ASSIGN   P_ROLE not assigned to P_USER (or no user comparison):
*&                assigned (PRGN_RFC_ADD_USERS), user comparison
*&  USER_WAITING  hint: the role does not exist yet (step Basis)
*&  Uninstall
*&  UNINST_USER   assignment of P_ROLE to P_USER removed
*&  UNINST_ROLE   role deleted (only if this report created it)
*&  UNINST_MENU   role of other origin: catalogs removed from its menu,
*&                authorizations merged; the role stays
*&  UNINST_BCAT   references of the apps removed from P_BCAT
*&  UNINST_APP    launchpad app deleted (launchpad API)
*&  UNINST_SU24   SU24 values deleted (SU24 API)
*&  UNINST_CAT    technical catalog deleted (launchpad API)
*&  General
*&  NO_AUTH       a chosen step lacks authorizations: skipped
*&  CONTENT_ERROR the input is incomplete (e.g. an app in a catalog that
*&                is neither given nor in the system)
*&
*& A program can call the report via SUBMIT with the content as JSON
*& (P_JSON, several apps and catalogs) and read the findings from
*& memory ID ZAIK_APP_DEPLOYER (P_NODISP, P_ITEM: see below).
*&---------------------------------------------------------------------*

TABLES sscrfields.

" which steps run; a step without authorization is locked (see header)
SELECTION-SCREEN BEGIN OF BLOCK stp WITH FRAME TITLE t_stp.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_sdev AS CHECKBOX DEFAULT 'X' USER-COMMAND stp MODIF ID dev.
    SELECTION-SCREEN COMMENT 3(70) c_sdev FOR FIELD p_sdev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_sbas AS CHECKBOX USER-COMMAND stp MODIF ID bas.
    SELECTION-SCREEN COMMENT 3(70) c_sbas FOR FIELD p_sbas.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_susr AS CHECKBOX USER-COMMAND stp MODIF ID usr.
    SELECTION-SCREEN COMMENT 3(70) c_susr FOR FIELD p_susr.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK stp.

" shared by the steps: the object and its technical catalog (Developer and Basis)
SELECTION-SCREEN BEGIN OF BLOCK obj WITH FRAME TITLE t_obj.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_srvb FOR FIELD p_srvb.
    PARAMETERS p_srvb TYPE sobj_name.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_jobc FOR FIELD p_jobc.
    PARAMETERS p_jobc TYPE sobj_name.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_cat FOR FIELD p_cat.
    PARAMETERS p_cat TYPE c LENGTH 60.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK obj.

" step 1: launchpad app and SU24 values (package and request: where the content is created)
SELECTION-SCREEN BEGIN OF BLOCK dev WITH FRAME TITLE t_dev.
  SELECTION-SCREEN COMMENT /1(79) c_ndev MODIF ID nd1.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_newcat AS CHECKBOX DEFAULT 'X' MODIF ID dev.
    SELECTION-SCREEN COMMENT 3(60) c_newcat FOR FIELD p_newcat.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_cattl FOR FIELD p_cattl.
    PARAMETERS p_cattl TYPE c LENGTH 60 LOWER CASE MODIF ID dev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_semobj FOR FIELD p_semobj.
    PARAMETERS p_semobj TYPE c LENGTH 30 LOWER CASE MODIF ID dev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_action FOR FIELD p_action.
    PARAMETERS p_action TYPE c LENGTH 60 LOWER CASE MODIF ID dev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_ui5id FOR FIELD p_ui5id.
    PARAMETERS p_ui5id TYPE c LENGTH 70 LOWER CASE MODIF ID dev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_bsp FOR FIELD p_bsp.
    PARAMETERS p_bsp TYPE c LENGTH 30 MODIF ID dev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_title FOR FIELD p_title.
    PARAMETERS p_title TYPE c LENGTH 60 LOWER CASE MODIF ID dev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_subtl FOR FIELD p_subtl.
    PARAMETERS p_subtl TYPE c LENGTH 60 LOWER CASE MODIF ID dev.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_start AS CHECKBOX DEFAULT 'X' MODIF ID dev.
    SELECTION-SCREEN COMMENT 3(60) c_start FOR FIELD p_start.
  SELECTION-SCREEN END OF LINE.
  " package and request stay open: the authorization check depends on the package
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_facnac FOR FIELD p_facnac.
    PARAMETERS p_facnac TYPE devclass.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_trkorr FOR FIELD p_trkorr.
    PARAMETERS p_trkorr TYPE trkorr.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK dev.

" step 2: role and business catalog (role administration); roles have no package, the business
" catalog is client customizing without request
SELECTION-SCREEN BEGIN OF BLOCK bas WITH FRAME TITLE t_bas.
  SELECTION-SCREEN COMMENT /1(79) c_nbas MODIF ID nd2.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_role FOR FIELD p_role.
    PARAMETERS p_role TYPE agr_name.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_newrol AS CHECKBOX DEFAULT 'X' MODIF ID bas.
    SELECTION-SCREEN COMMENT 3(60) c_newrol FOR FIELD p_newrol.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_rolds FOR FIELD p_rolds.
    PARAMETERS p_rolds TYPE c LENGTH 80 VISIBLE LENGTH 40 LOWER CASE MODIF ID bas.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_rltrk FOR FIELD p_rltrk.
    PARAMETERS p_rltrk TYPE trkorr.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_bcat FOR FIELD p_bcat.
    PARAMETERS p_bcat TYPE c LENGTH 35 MODIF ID bas.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_newbct AS CHECKBOX DEFAULT 'X' MODIF ID bas.
    SELECTION-SCREEN COMMENT 3(60) c_newbct FOR FIELD p_newbct.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK bas.

" step 3: the role for a user (default: yourself)
SELECTION-SCREEN BEGIN OF BLOCK usr WITH FRAME TITLE t_usr.
  SELECTION-SCREEN COMMENT /1(79) c_nusr MODIF ID nd3.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_user FOR FIELD p_user.
    PARAMETERS p_user TYPE xubname DEFAULT sy-uname.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK usr.

SELECTION-SCREEN BEGIN OF BLOCK run WITH FRAME TITLE t_run.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_uninst AS CHECKBOX USER-COMMAND stp.
    SELECTION-SCREEN COMMENT 3(60) c_uninst FOR FIELD p_uninst.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_test AS CHECKBOX DEFAULT 'X'.
    SELECTION-SCREEN COMMENT 3(60) c_test FOR FIELD p_test.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK run.

" SUBMIT only: content as JSON instead of the fields of the object and Developer blocks -
" {"catalogs":[{"id","titles":[{"langu","title"}]}],
"  "apps":[{"catalog","semanticObject","action","ui5AppId","bsp","texts":[{"langu","title","subtitle"}]}],
"  "su24":[{"object","name","authorizations":[{"object","okflag","fields":[{"field","values":[]}]}]}]}
PARAMETERS p_json TYPE string NO-DISPLAY.
" SUBMIT only: execute only the finding '<category> <object> <name>'
PARAMETERS p_item TYPE string NO-DISPLAY.
" SUBMIT only: no list, findings in memory ID ZAIK_APP_DEPLOYER
PARAMETERS p_nodisp TYPE abap_bool NO-DISPLAY.


CLASS lcl_deployer DEFINITION FINAL.
  PUBLIC SECTION.
    TYPES: BEGIN OF ty_text,
             langu    TYPE string,
             title    TYPE string,
             subtitle TYPE string,
           END OF ty_text,
           tt_text TYPE STANDARD TABLE OF ty_text WITH EMPTY KEY,
           BEGIN OF ty_catalog,
             id     TYPE string,
             titles TYPE tt_text,
           END OF ty_catalog,
           BEGIN OF ty_app,
             catalog         TYPE string,
             semantic_object TYPE string,
             action          TYPE string,
             ui5_app_id      TYPE string,
             bsp             TYPE string,
             texts           TYPE tt_text,
           END OF ty_app,
           BEGIN OF ty_field,
             field  TYPE string,
             values TYPE string_table,
           END OF ty_field,
           BEGIN OF ty_auth,
             object TYPE string,
             okflag TYPE string,
             fields TYPE STANDARD TABLE OF ty_field WITH EMPTY KEY,
           END OF ty_auth,
           BEGIN OF ty_su24,
             object         TYPE string,
             name           TYPE string,
             authorizations TYPE STANDARD TABLE OF ty_auth WITH EMPTY KEY,
           END OF ty_su24,
           BEGIN OF ty_content,
             catalogs TYPE STANDARD TABLE OF ty_catalog WITH EMPTY KEY,
             apps     TYPE STANDARD TABLE OF ty_app WITH EMPTY KEY,
             su24     TYPE STANDARD TABLE OF ty_su24 WITH EMPTY KEY,
           END OF ty_content,
           " one finding; the same structure is read by callers (memory ID ZAIK_APP_DEPLOYER)
           BEGIN OF ty_row,
             category TYPE c LENGTH 14,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             info     TYPE string,
             action   TYPE string,      " empty = hint only
             follow   TYPE abap_bool,   " follow-up (not part of the content itself)
             result   TYPE string,
             failed   TYPE abap_bool,   " the action failed (explicit, not read from RESULT)
           END OF ty_row,
           tt_row TYPE STANDARD TABLE OF ty_row WITH EMPTY KEY.

    CONSTANTS: c_memory_id TYPE c LENGTH 17 VALUE 'ZAIK_APP_DEPLOYER',
               c_dev       TYPE string VALUE `Developer`,
               c_bas       TYPE string VALUE `Basis`,
               c_usr       TYPE string VALUE `My user`,
               " comment line 1 of a role this report creates; only such a role is changed or deleted
               c_role_mark TYPE agr_title VALUE 'Created by ZAIK_APP_DEPLOYER (Basis step)'.

    METHODS run.
    " authorizations a step lacks (empty = all there), from the values on the screen
    CLASS-METHODS missing_auth IMPORTING i_step TYPE string RETURNING VALUE(r) TYPE string.
    CLASS-METHODS explain IMPORTING i_category TYPE csequence RETURNING VALUE(r) TYPE string.

  PRIVATE SECTION.
    DATA ms_content TYPE ty_content.
    DATA mt_rows    TYPE tt_row.
    DATA mv_error   TYPE string.
    DATA mv_failed  TYPE abap_bool.   " an action of the running EXECUTE( ) failed (set by FAIL( ))

    METHODS read_input.
    METHODS step IMPORTING i_step TYPE string i_selected TYPE abap_bool.
    METHODS detect.
    METHODS detect_uninstall.
    METHODS detect_basis.
    METHODS detect_role.
    METHODS detect_bcat.
    METHODS detect_user.
    METHODS detect_uninstall_basis.
    METHODS detect_uninstall_user.
    METHODS execute IMPORTING i_test TYPE abap_bool CHANGING cs_row TYPE ty_row.
    METHODS add IMPORTING i_category TYPE csequence
                          i_object   TYPE trobjtype
                          i_name     TYPE csequence
                          i_info     TYPE csequence
                          i_action   TYPE csequence OPTIONAL
                          i_follow   TYPE abap_bool DEFAULT abap_false.
    METHODS create_catalog IMPORTING i_name TYPE csequence i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS create_lp_app  IMPORTING i_name TYPE csequence i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS create_su24    IMPORTING i_object TYPE trobjtype i_name TYPE csequence i_test TYPE abap_bool
                           RETURNING VALUE(r) TYPE string.
    METHODS delete_app     IMPORTING i_name TYPE csequence i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS delete_su24    IMPORTING i_object TYPE trobjtype i_name TYPE csequence i_test TYPE abap_bool
                           RETURNING VALUE(r) TYPE string.
    METHODS delete_catalog IMPORTING i_name TYPE csequence i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS create_role    IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS delete_role    IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS remove_menu    IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS generate_role  EXPORTING e_rc TYPE i et_return TYPE bapirettab.
    METHODS fill_bcat      IMPORTING i_test TYPE abap_bool i_uninst TYPE abap_bool DEFAULT abap_false
                           RETURNING VALUE(r) TYPE string.
    METHODS assign_role    IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS unassign_role  IMPORTING i_test TYPE abap_bool RETURNING VALUE(r) TYPE string.
    METHODS role_exists RETURNING VALUE(r) TYPE abap_bool.
    METHODS role_by_deployer RETURNING VALUE(r) TYPE abap_bool.
    METHODS sap_role RETURNING VALUE(r) TYPE abap_bool.
    METHODS su24_diff IMPORTING is_su24 TYPE ty_su24 i_name TYPE usobhash-name i_type TYPE usobhash-type
                      RETURNING VALUE(rt) TYPE string_table.
    METHODS menu_nodes RETURNING VALUE(rt) TYPE string_table.
    METHODS open_fields RETURNING VALUE(rt) TYPE string_table.
    METHODS role_missing_catalogs RETURNING VALUE(rt) TYPE string_table.
    METHODS app_chips RETURNING VALUE(rt) TYPE string_table.
    METHODS user RETURNING VALUE(r) TYPE xubname.
    METHODS return_errors IMPORTING it_return TYPE bapirettab RETURNING VALUE(r) TYPE string.
    METHODS app_of IMPORTING i_name TYPE csequence RETURNING VALUE(rs) TYPE ty_app.
    METHODS catalog_references IMPORTING i_catalog TYPE csequence i_broken TYPE abap_bool
                               RETURNING VALUE(r) TYPE string.
    METHODS app_index IMPORTING i_bsp TYPE csequence RETURNING VALUE(r) TYPE string.
    METHODS stable_id IMPORTING i_key TYPE string RETURNING VALUE(r) TYPE string.
    METHODS exception_text IMPORTING ix TYPE REF TO cx_root RETURNING VALUE(r) TYPE string.
    METHODS fail IMPORTING i_text TYPE csequence RETURNING VALUE(r) TYPE string.
    METHODS rec IMPORTING i_object TYPE trobjtype i_name TYPE csequence i_default TYPE csequence OPTIONAL
                          i_test TYPE abap_bool DEFAULT abap_false RETURNING VALUE(r) TYPE string.
    METHODS tadir_exists IMPORTING i_object TYPE trobjtype i_name TYPE csequence RETURNING VALUE(r) TYPE abap_bool.
    CLASS-METHODS develop IMPORTING i_type TYPE csequence i_activity TYPE activ_auth i_package TYPE devclass
                          RETURNING VALUE(r) TYPE abap_bool.
    CLASS-METHODS role_auth IMPORTING i_activity TYPE activ_auth RETURNING VALUE(r) TYPE abap_bool.
    METHODS display.
ENDCLASS.


CLASS lcl_deployer IMPLEMENTATION.

  METHOD run.
    read_input( ).
    IF mv_error IS NOT INITIAL.
      add( i_category = 'CONTENT_ERROR' i_object = 'PROG' i_name = sy-repid i_info = mv_error ).
    ELSEIF p_uninst = abap_true.
      " reverse order: the assignment and the role (it lists the catalog) before the content
      step( i_step = c_usr i_selected = p_susr ).
      step( i_step = c_bas i_selected = p_sbas ).
      step( i_step = c_dev i_selected = p_sdev ).
    ELSE.
      " step by step: each step checks what the earlier steps of this run have created
      step( i_step = c_dev i_selected = p_sdev ).
      step( i_step = c_bas i_selected = p_sbas ).
      step( i_step = c_usr i_selected = p_susr ).
    ENDIF.
    IF p_item IS NOT INITIAL.
      " the executed finding; NO_AUTH says why a step did not run
      DELETE mt_rows WHERE category <> 'NO_AUTH' AND ( action IS INITIAL OR result IS INITIAL ).
    ENDIF.
    EXPORT rows = mt_rows TO MEMORY ID c_memory_id.
    IF p_nodisp = abap_false.
      display( ).
    ENDIF.
  ENDMETHOD.


  METHOD step.
    " detect what the step lacks, then execute it: every finding with an action, or only P_ITEM;
    " a test run says what it would do
    CHECK i_selected = abap_true.
    DATA(lv_missing) = missing_auth( i_step ).
    IF lv_missing IS NOT INITIAL.
      add( i_category = 'NO_AUTH' i_object = 'USER' i_name = sy-uname i_follow = abap_true
           i_info = |Step { i_step } skipped - no authorization: { lv_missing }| ).
      RETURN.
    ENDIF.
    DATA(lv_from) = lines( mt_rows ) + 1.
    CASE i_step.
      WHEN c_dev.
        IF p_uninst = abap_true. detect_uninstall( ). ELSE. detect( ). ENDIF.
      WHEN c_bas.
        IF p_uninst = abap_true. detect_uninstall_basis( ). ELSE. detect_basis( ). ENDIF.
      WHEN c_usr.
        IF p_uninst = abap_true. detect_uninstall_user( ). ELSE. detect_user( ). ENDIF.
    ENDCASE.
    LOOP AT mt_rows ASSIGNING FIELD-SYMBOL(<ls_row>) FROM lv_from WHERE action IS NOT INITIAL.
      IF p_item IS NOT INITIAL AND condense( p_item ) <> |{ <ls_row>-category } { <ls_row>-object } { <ls_row>-obj_name }|.
        CONTINUE.
      ENDIF.
      execute( EXPORTING i_test = p_test CHANGING cs_row = <ls_row> ).
    ENDLOOP.
  ENDMETHOD.


  METHOD missing_auth.
    " the authorizations SAP's APIs check (see header); empty = all there
    DATA lt_missing TYPE string_table.
    CASE i_step.
      WHEN c_dev.
        DATA(lv_act) = CONV activ_auth( COND #( WHEN p_uninst = abap_true THEN '06' ELSE '01' ) ).
        " uninstall: the objects keep their package - checked for any package
        DATA(lv_package) = COND devclass( WHEN p_uninst = abap_false THEN p_facnac ).
        DATA(lv_in) = COND string( WHEN lv_package IS NOT INITIAL THEN | in { lv_package }| ).
        IF develop( i_type = 'UIAC' i_activity = lv_act i_package = lv_package ) = abap_false.
          APPEND |S_DEVELOP UIAC{ lv_in } activity { lv_act }| TO lt_missing.
        ENDIF.
        IF develop( i_type = 'UIAD' i_activity = lv_act i_package = lv_package ) = abap_false.
          APPEND |S_DEVELOP UIAD{ lv_in } activity { lv_act }| TO lt_missing.
        ENDIF.
        IF p_start = abap_true OR p_json IS NOT INITIAL.
          lv_act = COND #( WHEN p_uninst = abap_true THEN '06' ELSE '02' ).
          IF develop( i_type = 'SUSK' i_activity = lv_act i_package = '' ) = abap_false.
            APPEND |S_DEVELOP SUSK activity { lv_act }| TO lt_missing.
          ENDIF.
        ENDIF.
      WHEN c_bas.
        CHECK p_role IS NOT INITIAL.
        DATA lt_acts TYPE STANDARD TABLE OF activ_auth WITH EMPTY KEY.
        IF p_uninst = abap_true.
          lt_acts = VALUE #( ( '06' ) ).
        ELSE.
          lt_acts = VALUE #( ( '02' ) ( '64' ) ).
          SELECT SINGLE @abap_true FROM agr_define WHERE agr_name = @p_role INTO @DATA(lv_exists).
          IF lv_exists = abap_false AND p_newrol = abap_true.
            INSERT '01' INTO lt_acts INDEX 1.
          ENDIF.
          IF p_rltrk IS NOT INITIAL.
            APPEND '21' TO lt_acts.
          ENDIF.
        ENDIF.
        LOOP AT lt_acts INTO DATA(lv_role_act).
          IF role_auth( lv_role_act ) = abap_false.
            APPEND |S_USER_AGR { p_role } activity { lv_role_act }| TO lt_missing.
          ENDIF.
        ENDLOOP.
      WHEN c_usr.
        CHECK p_role IS NOT INITIAL.
        IF role_auth( '22' ) = abap_false.
          APPEND |S_USER_AGR { p_role } activity 22| TO lt_missing.
        ENDIF.
        DATA(lv_user) = COND xubname( WHEN p_user IS INITIAL THEN sy-uname ELSE p_user ).
        SELECT SINGLE class FROM usr02 WHERE bname = @lv_user INTO @DATA(lv_class).
        AUTHORITY-CHECK OBJECT 'S_USER_GRP' ID 'CLASS' FIELD lv_class ID 'ACTVT' FIELD '22'.
        IF sy-subrc <> 0.
          AUTHORITY-CHECK OBJECT 'S_USER_GRP' ID 'CLASS' FIELD lv_class ID 'ACTVT' FIELD '02'.
          IF sy-subrc <> 0.
            APPEND |S_USER_GRP user group '{ lv_class }' activity 22| TO lt_missing.
          ENDIF.
        ENDIF.
    ENDCASE.
    r = concat_lines_of( table = lt_missing sep = `, ` ).
  ENDMETHOD.


  METHOD develop.
    IF i_package IS INITIAL.
      AUTHORITY-CHECK OBJECT 'S_DEVELOP'
        ID 'DEVCLASS' DUMMY
        ID 'OBJTYPE'  FIELD i_type
        ID 'OBJNAME'  DUMMY
        ID 'P_GROUP'  DUMMY
        ID 'ACTVT'    FIELD i_activity.
    ELSE.
      AUTHORITY-CHECK OBJECT 'S_DEVELOP'
        ID 'DEVCLASS' FIELD i_package
        ID 'OBJTYPE'  FIELD i_type
        ID 'OBJNAME'  DUMMY
        ID 'P_GROUP'  DUMMY
        ID 'ACTVT'    FIELD i_activity.
    ENDIF.
    r = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.


  METHOD role_auth.
    AUTHORITY-CHECK OBJECT 'S_USER_AGR' ID 'ACT_GROUP' FIELD p_role ID 'ACTVT' FIELD i_activity.
    r = xsdbool( sy-subrc = 0 ).
  ENDMETHOD.


  METHOD read_input.
    " JSON of a calling program, else the screen (one service binding or job catalog)
    IF p_json IS NOT INITIAL.
      TRY.
          /ui2/cl_json=>deserialize( EXPORTING json        = p_json
                                               pretty_name = /ui2/cl_json=>pretty_mode-camel_case
                                     CHANGING  data        = ms_content ).
        CATCH cx_root INTO DATA(lx_json).
          mv_error = |P_JSON is no valid JSON: { lx_json->get_text( ) }|.
      ENDTRY.
      RETURN.
    ENDIF.
    IF p_srvb IS INITIAL AND p_jobc IS INITIAL AND p_cat IS INITIAL.
      mv_error = `Enter a service binding, an application job catalog or a technical catalog`.
      RETURN.
    ENDIF.
    DATA(lv_langu) = CONV string( sy-langu ).
    IF p_cat IS NOT INITIAL.
      APPEND VALUE #( id     = to_upper( condense( p_cat ) )
                      titles = VALUE #( ( langu = lv_langu
                                          title = COND #( WHEN p_cattl IS NOT INITIAL THEN condense( p_cattl )
                                                          ELSE to_upper( condense( p_cat ) ) ) ) ) )
             TO ms_content-catalogs.
    ENDIF.
    IF p_srvb IS NOT INITIAL AND p_semobj IS NOT INITIAL.
      APPEND VALUE #( catalog         = to_upper( condense( p_cat ) )
                      semantic_object = condense( p_semobj )
                      action          = condense( p_action )
                      ui5_app_id      = condense( p_ui5id )
                      bsp             = to_upper( condense( p_bsp ) )
                      texts           = VALUE #( ( langu = lv_langu title = condense( p_title )
                                                   subtitle = condense( p_subtl ) ) ) ) TO ms_content-apps.
    ENDIF.
    IF p_start = abap_true.
      IF p_srvb IS NOT INITIAL.
        " the service group of an OData V4 service binding has the name of the binding
        APPEND VALUE #( object = `G4BA` name = to_upper( condense( p_srvb ) )
                        authorizations = VALUE #( ( object = `S_START` okflag = `X` ) ) ) TO ms_content-su24.
      ENDIF.
      IF p_jobc IS NOT INITIAL.
        APPEND VALUE #( object = `SAJC` name = to_upper( condense( p_jobc ) )
                        authorizations = VALUE #( ( object = `S_START` okflag = `X` ) ) ) TO ms_content-su24.
      ENDIF.
    ENDIF.
  ENDMETHOD.


  METHOD detect.
    " step Developer: what the content defines but the system lacks
    IF ( ms_content-catalogs IS NOT INITIAL OR ms_content-apps IS NOT INITIAL ) AND p_facnac IS INITIAL.
      add( i_category = 'CONTENT_ERROR' i_object = 'DEVC' i_name = `P_FACNAC`
           i_info = `Enter the package for launchpad content (Standard ABAP, not in a repository)` ).
      RETURN.
    ENDIF.
    LOOP AT ms_content-catalogs INTO DATA(ls_catalog).
      SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_catalog-id INTO @DATA(lv_catalog).
      IF sy-subrc <> 0 AND p_newcat = abap_false.
        add( i_category = 'CAT_MISSING' i_object = 'UIAC' i_name = ls_catalog-id
             i_info = `Technical launchpad catalog missing - not created (option "create if missing" is off)` ).
      ELSEIF sy-subrc <> 0.
        add( i_category = 'LP_CATALOG' i_object = 'UIAC' i_name = ls_catalog-id
             i_info = `Technical launchpad catalog missing`
             i_action = `Create (launchpad API)` ).
      ELSE.
        DATA(lv_broken) = catalog_references( i_catalog = ls_catalog-id i_broken = abap_true ).
        IF lv_broken IS NOT INITIAL.
          add( i_category = 'LP_BROKEN_REF' i_object = 'UIAC' i_name = ls_catalog-id i_follow = abap_true
               i_info = |Business catalog(s) point to apps of { ls_catalog-id } that no longer exist: { lv_broken } | &&
                        |- add the apps there again (Launchpad Content Manager), then regenerate the roles| ).
        ENDIF.
      ENDIF.
      CLEAR lv_catalog.
    ENDLOOP.
    LOOP AT ms_content-apps INTO DATA(ls_app).
      DATA(lv_name) = |{ ls_app-semantic_object }-{ ls_app-action }|.
      SELECT SINGLE app_id FROM sui_tm_mm_app
        WHERE cat_id = @ls_app-catalog AND sem_obj = @ls_app-semantic_object AND sem_act = @ls_app-action
        INTO @DATA(lv_app_id).
      IF sy-subrc = 0.
        CLEAR lv_app_id.
        CONTINUE.
      ENDIF.
      IF tadir_exists( i_object = 'WAPA' i_name = ls_app-bsp ) = abap_false.
        CONTINUE.   " BSP not installed (yet)
      ENDIF.
      SELECT SINGLE @abap_true FROM sui_tm_mm_cat WHERE id = @ls_app-catalog INTO @DATA(lv_cat_exists).
      IF sy-subrc <> 0 AND NOT line_exists( ms_content-catalogs[ id = ls_app-catalog ] ).
        add( i_category = 'CONTENT_ERROR' i_object = 'UIAD' i_name = lv_name
             i_info = |Catalog { ls_app-catalog } of app { ls_app-ui5_app_id } is missing and has no title - not created| ).
        CONTINUE.
      ELSEIF sy-subrc <> 0 AND p_newcat = abap_false.
        CONTINUE.   " CAT_MISSING says it
      ENDIF.
      CLEAR lv_cat_exists.
      add( i_category = 'LP_APP' i_object = 'UIAD' i_name = lv_name
           i_info = |Launchpad app missing: { ls_app-ui5_app_id } (BSP { ls_app-bsp }) in catalog { ls_app-catalog }|
           i_action = `Create (launchpad API)` ).
    ENDLOOP.
    LOOP AT ms_content-su24 INTO DATA(ls_su24).
      DATA(lv_object) = CONV trobjtype( ls_su24-object ).
      CHECK tadir_exists( i_object = lv_object i_name = ls_su24-name ) = abap_true.
      SELECT SINGLE name, type FROM usobhash
        WHERE pgmid = 'R3TR' AND object = @lv_object AND obj_name = @ls_su24-name
        INTO @DATA(ls_hash).
      IF sy-subrc <> 0.
        add( i_category = 'SU24_WAITING' i_object = lv_object i_name = ls_su24-name i_follow = abap_true
             i_info = `Not registered for SU24 yet (no USOBHASH): activate the service binding, then run again` ).
        CONTINUE.
      ENDIF.
      SELECT SINGLE @abap_true FROM usobx_c WHERE name = @ls_hash-name AND type = @ls_hash-type
        INTO @DATA(lv_exists).
      IF lv_exists = abap_false.
        add( i_category = 'SU24_MISSING' i_object = lv_object i_name = ls_su24-name
             i_info = |No SU24 default values (hash { ls_hash-name }); { lines( ls_su24-authorizations ) } | &&
                      |authorization object(s) defined|
             i_action = `Create SU24 values (SU24 API)` ).
      ELSE.
        " the input is the default of the application: values that differ are written again
        DATA(lt_diff) = su24_diff( is_su24 = ls_su24 i_name = ls_hash-name i_type = ls_hash-type ).
        IF lt_diff IS NOT INITIAL.
          add( i_category = 'SU24_UPDATE' i_object = lv_object i_name = ls_su24-name
               i_info = |SU24 default values differ from the input: { concat_lines_of( table = lt_diff sep = `, ` ) }|
               i_action = `Update SU24 values (SU24 API)` ).
        ENDIF.
      ENDIF.
      CLEAR: lv_exists, ls_hash.
    ENDLOOP.
  ENDMETHOD.


  METHOD detect_uninstall.
    " step Developer, uninstall: what exists of the content - apps and SU24 values first, the catalogs last
    LOOP AT ms_content-apps INTO DATA(ls_app).
      SELECT SINGLE app_id FROM sui_tm_mm_app
        WHERE cat_id = @ls_app-catalog AND sem_obj = @ls_app-semantic_object AND sem_act = @ls_app-action
        INTO @DATA(lv_app_id).
      IF sy-subrc = 0.
        add( i_category = 'UNINST_APP' i_object = 'UIAD' i_name = |{ ls_app-semantic_object }-{ ls_app-action }|
             i_info = |Launchpad app { lv_app_id } ({ ls_app-ui5_app_id }) in catalog { ls_app-catalog }|
             i_action = `Delete (launchpad API)` ).
      ENDIF.
      CLEAR lv_app_id.
    ENDLOOP.
    LOOP AT ms_content-su24 INTO DATA(ls_su24).
      DATA(lv_object) = CONV trobjtype( ls_su24-object ).
      SELECT SINGLE h~name FROM usobhash AS h
        INNER JOIN usobx_c AS x ON x~name = h~name AND x~type = h~type
        WHERE h~pgmid = 'R3TR' AND h~object = @lv_object AND h~obj_name = @ls_su24-name
        INTO @DATA(lv_hash).
      IF sy-subrc = 0.
        add( i_category = 'UNINST_SU24' i_object = lv_object i_name = ls_su24-name
             i_info = |SU24 default values (hash { lv_hash })|
             i_action = `Delete (SU24 API)` ).
      ENDIF.
      CLEAR lv_hash.
    ENDLOOP.
    LOOP AT ms_content-catalogs INTO DATA(ls_catalog).
      SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_catalog-id INTO @DATA(lv_catalog).
      IF sy-subrc = 0.
        add( i_category = 'UNINST_CAT' i_object = 'UIAC' i_name = ls_catalog-id
             i_info = `Technical launchpad catalog`
             i_action = `Delete (launchpad API)` ).
      ENDIF.
      CLEAR lv_catalog.
    ENDLOOP.
  ENDMETHOD.


  METHOD detect_basis.
    " step Basis: role P_ROLE (technical catalogs in the menu) and business catalog P_BCAT
    IF ms_content-catalogs IS INITIAL.
      add( i_category = 'CONTENT_ERROR' i_object = 'UIAC' i_name = `P_CAT`
           i_info = `Step Basis: enter the technical catalog` ).
      RETURN.
    ENDIF.
    IF p_role IS INITIAL AND p_bcat IS INITIAL.
      add( i_category = 'CONTENT_ERROR' i_object = 'ACGR' i_name = `P_ROLE`
           i_info = `Step Basis: enter a role or a business catalog` ).
      RETURN.
    ENDIF.
    IF p_role IS NOT INITIAL.
      detect_role( ).
    ENDIF.
    IF p_bcat IS NOT INITIAL.
      detect_bcat( ).
    ENDIF.
  ENDMETHOD.


  METHOD detect_role.
    DATA(lv_exists) = role_exists( ).
    " an existing role of another origin is extended as well (catalogs into the menu, authorizations
    " merged with the existing ones); only an SAP role is never changed - it is copied first
    IF lv_exists = abap_true AND sap_role( ) = abap_true.
      add( i_category = 'ROLE_FOREIGN' i_object = 'ACGR' i_name = p_role i_follow = abap_true
           i_info = |Role { p_role } is an SAP role - not changed; copy it to the customer namespace. Catalog(s) | &&
                    |for its menu: { concat_lines_of( table = VALUE string_table(
                                     FOR ls_cat IN ms_content-catalogs ( ls_cat-id ) ) sep = `, ` ) }| ).
      RETURN.
    ENDIF.
    " the role takes its apps and authorizations from the technical catalogs: they have to exist; in a
    " test run those that step Developer of this run creates count as there
    DATA lt_absent TYPE string_table.
    DATA(lv_pending) = abap_false.
    LOOP AT ms_content-catalogs INTO DATA(ls_wait).
      SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_wait-id INTO @DATA(lv_cat_id).
      IF sy-subrc <> 0.
        IF p_test = abap_true AND line_exists( mt_rows[ category = 'LP_CATALOG' obj_name = ls_wait-id ] ).
          lv_pending = abap_true.
        ELSE.
          APPEND ls_wait-id TO lt_absent.
        ENDIF.
      ENDIF.
      CLEAR lv_cat_id.
    ENDLOOP.
    IF lt_absent IS NOT INITIAL.
      add( i_category = 'ROLE_WAITING' i_object = 'ACGR' i_name = p_role i_follow = abap_true
           i_info = |Technical catalog(s) { concat_lines_of( table = lt_absent sep = `, ` ) } missing - the role | &&
                    |takes them when they exist (step Developer), then run again| ).
      RETURN.
    ENDIF.
    IF lv_exists = abap_false AND p_newrol = abap_false.
      add( i_category = 'ROLE_MISSING' i_object = 'ACGR' i_name = p_role i_follow = abap_true
           i_info = |Role { p_role } missing - not created (option "create if missing" is off)| ).
      RETURN.
    ENDIF.
    DATA(lt_missing) = role_missing_catalogs( ).
    " SU24 proposals written after the role was generated: authorization objects in SU24 of the
    " applications, but not in the role
    DATA lt_lacks TYPE string_table.
    IF lv_exists = abap_true.
      LOOP AT ms_content-su24 INTO DATA(ls_su24).
        LOOP AT ls_su24-authorizations INTO DATA(ls_auth) WHERE okflag = `Y`.
          CHECK NOT line_exists( lt_lacks[ table_line = ls_auth-object ] ).
          SELECT SINGLE @abap_true FROM usobhash AS h
            INNER JOIN usobx_c AS x ON x~name = h~name AND x~type = 'HT'
            WHERE h~pgmid = 'R3TR' AND h~object = @ls_su24-object AND h~obj_name = @ls_su24-name
              AND x~object = @ls_auth-object
            INTO @DATA(lv_in_su24).
          CHECK sy-subrc = 0.
          SELECT SINGLE @abap_true FROM agr_1251
            WHERE agr_name = @p_role AND object = @ls_auth-object AND deleted = @space
            INTO @DATA(lv_in_role).
          IF sy-subrc <> 0.
            APPEND ls_auth-object TO lt_lacks.
          ENDIF.
          CLEAR: lv_in_su24, lv_in_role.
        ENDLOOP.
      ENDLOOP.
    ENDIF.
    " the profile counts only when it is generated (AGR_1016 holds the name also before)
    SELECT SINGLE @abap_true FROM agr_1016 AS a INNER JOIN usr10 AS u ON u~profn = a~profile
      WHERE a~agr_name = @p_role INTO @DATA(lv_has_profile).
    " open fields the SU24 input gives a value for: the role takes them when it is merged again
    DATA lt_fillable TYPE string_table.
    IF lv_exists = abap_true.
      LOOP AT open_fields( ) INTO DATA(lv_open).
        SPLIT lv_open AT '-' INTO DATA(lv_open_obj) DATA(lv_open_field).
        LOOP AT ms_content-su24 INTO DATA(ls_fill).
          LOOP AT ls_fill-authorizations INTO DATA(ls_fill_auth) WHERE object = lv_open_obj.
            IF line_exists( ls_fill_auth-fields[ field = lv_open_field ] )
            AND ls_fill_auth-fields[ field = lv_open_field ]-values IS NOT INITIAL
            AND NOT line_exists( lt_fillable[ table_line = lv_open ] ).
              APPEND lv_open TO lt_fillable.
            ENDIF.
          ENDLOOP.
        ENDLOOP.
      ENDLOOP.
    ENDIF.
    IF lv_exists = abap_false OR lt_missing IS NOT INITIAL OR lv_has_profile = abap_false
    OR lt_lacks IS NOT INITIAL OR lt_fillable IS NOT INITIAL OR lv_pending = abap_true.
      add( i_category = 'ROLE_UPDATE' i_object = 'ACGR' i_name = p_role i_follow = abap_true
           i_info = COND string(
                      WHEN lv_exists = abap_false THEN |Role { p_role } missing|
                      WHEN lt_missing IS NOT INITIAL OR lv_pending = abap_true
                        THEN |Role { p_role } lacks catalog(s) { concat_lines_of( table = lt_missing sep = `, ` ) }|
                      WHEN lt_lacks IS NOT INITIAL
                        THEN |Role { p_role } lacks SU24 authorization(s) { concat_lines_of( table = lt_lacks sep = `, ` ) }|
                      WHEN lt_fillable IS NOT INITIAL
                        THEN |Role { p_role }: open field(s) { concat_lines_of( table = lt_fillable sep = `, ` ) } | &&
                             |have SU24 values now|
                      ELSE |Role { p_role } has no generated profile| ) &&
                    COND string( WHEN lv_pending = abap_true THEN ` (catalog created by step Developer first)` )
           i_action = `Create/extend role (PFCG API)` ).
      RETURN.
    ENDIF.
    " fields without a value get no * - the role administration maintains them (e.g. which processes)
    DATA(lt_open) = open_fields( ).
    IF lt_open IS NOT INITIAL.
      add( i_category = 'ROLE_OPEN' i_object = 'ACGR' i_name = p_role i_follow = abap_true
           i_info = |Role { p_role }: open field(s) { concat_lines_of( table = lt_open sep = `, ` ) } - | &&
                    |no authorization until maintained in PFCG| ).
    ENDIF.
  ENDMETHOD.


  METHOD detect_bcat.
    " business catalog that references the apps of the technical catalog(s). A cross-client business
    " catalog (configuration) belongs to the role administration: the page builder API records it only
    " with a dialog - never changed by this report
    DATA(lv_page) = |X-SAP-UI2-CATALOGPAGE:{ p_bcat }|.
    SELECT SINGLE @abap_true FROM /ui2/pb_c_page WHERE id = @lv_page INTO @DATA(lv_conf).
    IF sy-subrc = 0.
      add( i_category = 'BCAT_FOREIGN' i_object = 'UIAC' i_name = p_bcat i_follow = abap_true
           i_info = |Business catalog { p_bcat } is cross-client (configuration) - not changed. | &&
                    |Add the apps of the technical catalog(s) in /UI2/FLPCM_CONF| ).
      RETURN.
    ENDIF.
    SELECT SINGLE @abap_true FROM /ui2/pb_c_pagem WHERE id = @lv_page INTO @DATA(lv_exists).
    IF lv_exists = abap_false AND p_newbct = abap_false.
      add( i_category = 'BCAT_MISSING' i_object = 'UIAC' i_name = p_bcat i_follow = abap_true
           i_info = |Business catalog { p_bcat } missing - not created (option "create if missing" is off)| ).
      RETURN.
    ENDIF.
    CLEAR mv_failed.
    DATA(lv_todo) = fill_bcat( abap_true ).
    DATA(lv_todo_failed) = mv_failed.
    CLEAR mv_failed.
    IF lv_todo_failed = abap_true.
      add( i_category = 'CONTENT_ERROR' i_object = 'UIAC' i_name = p_bcat i_info = lv_todo ).
    ELSEIF lv_todo IS NOT INITIAL.
      add( i_category = 'BCAT_UPDATE' i_object = 'UIAC' i_name = p_bcat i_follow = abap_true
           i_info = lv_todo
           i_action = `Fill business catalog (local)` ).
    ENDIF.
  ENDMETHOD.


  METHOD detect_user.
    " step My user: P_ROLE for P_USER, with the profile in the user master (user comparison)
    IF p_role IS INITIAL.
      add( i_category = 'CONTENT_ERROR' i_object = 'ACGR' i_name = `P_ROLE`
           i_info = `Step My user: enter the role` ).
      RETURN.
    ENDIF.
    DATA(lv_user) = user( ).
    IF role_exists( ) = abap_false.
      IF line_exists( mt_rows[ category = 'ROLE_UPDATE' ] ).
        add( i_category = 'USER_ASSIGN' i_object = 'USER' i_name = lv_user i_follow = abap_true
             i_info = |User { lv_user } does not have role { p_role } (created by step Basis first)|
             i_action = `Assign role (PFCG API)` ).
      ELSE.
        add( i_category = 'USER_WAITING' i_object = 'ACGR' i_name = p_role i_follow = abap_true
             i_info = |Role { p_role } does not exist - create it first (step Basis)| ).
      ENDIF.
      RETURN.
    ENDIF.
    SELECT SINGLE @abap_true FROM agr_users
      WHERE agr_name = @p_role AND uname = @lv_user AND from_dat <= @sy-datum AND to_dat >= @sy-datum
      INTO @DATA(lv_assigned).
    " assigned is not enough: the profile has to be in the user master (user comparison)
    SELECT SINGLE profile FROM agr_1016 WHERE agr_name = @p_role INTO @DATA(lv_profile).
    SELECT SINGLE @abap_true FROM ust04 WHERE bname = @lv_user AND profile = @lv_profile
      INTO @DATA(lv_compared).
    IF lv_assigned = abap_false OR lv_compared = abap_false.
      add( i_category = 'USER_ASSIGN' i_object = 'USER' i_name = lv_user i_follow = abap_true
           i_info = COND string( WHEN lv_assigned = abap_false THEN |User { lv_user } does not have role { p_role }|
                                 ELSE |User { lv_user } has role { p_role }, but not its profile (user comparison)| )
           i_action = `Assign role (PFCG API)` ).
    ENDIF.
  ENDMETHOD.


  METHOD detect_uninstall_basis.
    " step Basis, uninstall: a role this report created is deleted; from another role the technical
    " catalogs are removed from the menu; the references of the apps in the business catalog
    IF p_role IS NOT INITIAL AND role_exists( ) = abap_true.
      IF role_by_deployer( ) = abap_true.
        add( i_category = 'UNINST_ROLE' i_object = 'ACGR' i_name = p_role i_follow = abap_true
             i_info = |Role { p_role } (created by this report), incl. user assignments and profile|
             i_action = `Delete role (PFCG API)` ).
      ELSEIF sap_role( ) = abap_true.
        add( i_category = 'ROLE_FOREIGN' i_object = 'ACGR' i_name = p_role i_follow = abap_true
             i_info = |Role { p_role } is an SAP role - not changed| ).
      ELSE.
        DATA(lt_nodes) = menu_nodes( ).
        IF lt_nodes IS NOT INITIAL.
          add( i_category = 'UNINST_MENU' i_object = 'ACGR' i_name = p_role i_follow = abap_true
               i_info = |Role { p_role } (other origin, stays): { lines( lt_nodes ) } catalog node(s) of | &&
                        |{ concat_lines_of( table = VALUE string_table( FOR ls_c IN ms_content-catalogs ( ls_c-id ) )
                                            sep = `, ` ) } in the menu|
               i_action = `Remove catalogs from the menu (PFCG API)` ).
        ENDIF.
      ENDIF.
    ENDIF.
    IF p_bcat IS NOT INITIAL.
      DATA(lv_page) = |X-SAP-UI2-CATALOGPAGE:{ p_bcat }|.
      SELECT SINGLE @abap_true FROM /ui2/pb_c_page WHERE id = @lv_page INTO @DATA(lv_conf).
      IF sy-subrc = 0.
        add( i_category = 'BCAT_FOREIGN' i_object = 'UIAC' i_name = p_bcat i_follow = abap_true
             i_info = |Business catalog { p_bcat } is cross-client (configuration) - not changed. | &&
                      |Remove the apps in /UI2/FLPCM_CONF| ).
        RETURN.
      ENDIF.
      DATA(lv_todo) = fill_bcat( i_test = abap_true i_uninst = abap_true ).
      IF lv_todo IS NOT INITIAL.
        add( i_category = 'UNINST_BCAT' i_object = 'UIAC' i_name = p_bcat i_follow = abap_true
             i_info = lv_todo
             i_action = `Remove references (local)` ).
      ENDIF.
    ENDIF.
  ENDMETHOD.


  METHOD detect_uninstall_user.
    " step My user, uninstall: the assignment of P_ROLE to P_USER
    CHECK p_role IS NOT INITIAL AND role_exists( ) = abap_true.
    " the deletion of a role this report created (step Basis in the same run) removes the assignments
    CHECK p_sbas = abap_false OR role_by_deployer( ) = abap_false.
    DATA(lv_user) = user( ).
    SELECT SINGLE @abap_true FROM agr_users WHERE agr_name = @p_role AND uname = @lv_user INTO @DATA(lv_assigned).
    IF lv_assigned = abap_true.
      add( i_category = 'UNINST_USER' i_object = 'USER' i_name = lv_user i_follow = abap_true
           i_info = |User { lv_user } has role { p_role }|
           i_action = `Remove assignment (PFCG API)` ).
    ENDIF.
  ENDMETHOD.


  METHOD execute.
    CLEAR mv_failed.
    cs_row-result = SWITCH #( cs_row-category
                      WHEN 'LP_CATALOG'   THEN create_catalog( i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'LP_APP'       THEN create_lp_app( i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'SU24_MISSING' OR 'SU24_UPDATE'
                                          THEN create_su24( i_object = cs_row-object i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'ROLE_UPDATE'  THEN create_role( i_test )
                      WHEN 'BCAT_UPDATE'  THEN fill_bcat( i_test )
                      WHEN 'USER_ASSIGN'  THEN assign_role( i_test )
                      WHEN 'UNINST_USER'  THEN unassign_role( i_test )
                      WHEN 'UNINST_ROLE'  THEN delete_role( i_test )
                      WHEN 'UNINST_MENU'  THEN remove_menu( i_test )
                      WHEN 'UNINST_BCAT'  THEN fill_bcat( i_test = i_test i_uninst = abap_true )
                      WHEN 'UNINST_APP'   THEN delete_app( i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'UNINST_SU24'  THEN delete_su24( i_object = cs_row-object i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'UNINST_CAT'   THEN delete_catalog( i_name = cs_row-obj_name i_test = i_test )
                      ELSE fail( |ERROR: no action for category { cs_row-category }| ) ).
    cs_row-failed = mv_failed.
  ENDMETHOD.


  METHOD add.
    APPEND VALUE #( category = i_category object = i_object obj_name = i_name info = i_info
                    action = i_action follow = i_follow ) TO mt_rows.
  ENDMETHOD.


  METHOD create_catalog.
    READ TABLE ms_content-catalogs INTO DATA(ls_catalog) WITH KEY id = CONV string( i_name ).
    IF sy-subrc <> 0.
      r = fail( `ERROR: catalog not in the input` ).
      RETURN.
    ENDIF.
    IF p_facnac IS INITIAL.
      r = fail( `ERROR: P_FACNAC (package for launchpad content, Standard ABAP) is empty` ).
      RETURN.
    ENDIF.
    IF i_test = abap_true.
      r = |Create UIAC { i_name } in { p_facnac } (launchpad API), | &&
          |{ rec( i_object = 'UIAC' i_name = i_name i_default = p_facnac i_test = abap_true ) }|.
      RETURN.
    ENDIF.
    SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_catalog-id INTO @DATA(lv_exists).
    IF sy-subrc = 0.
      r = `Exists (created together with an app)`.
      RETURN.
    ENDIF.
    TRY.
        " via the factory: only it sets the buffer mode in which the writer takes the package
        DATA(lo_writer) = cl_sui_tm_api_factory=>get_cat_writer_instance( ).
        lo_writer->clear_buffer( ).
        lo_writer->add_new_catalog( VALUE #( id          = ls_catalog-id
                                             type        = 'CAT'
                                             title_table = VALUE #( FOR ls_title IN ls_catalog-titles
                                                                    ( langu = ls_title-langu
                                                                      title = ls_title-title ) ) ) ).
        lo_writer->write_to_database( iv_package                  = p_facnac
                                      iv_transport                = p_trkorr
                                      iv_transport_selection_mode = 'NO_TRANSPORT_SELECTION'
                                      iv_do_data_base_commit      = abap_true ).
        r = |Created in { p_facnac }, { rec( i_object = 'UIAC' i_name = ls_catalog-id i_default = p_facnac ) }|.
      CATCH cx_root INTO DATA(lx_error).
        r = fail( |ERROR: { exception_text( lx_error ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD app_of.
    LOOP AT ms_content-apps INTO DATA(ls_app).
      IF |{ ls_app-semantic_object }-{ ls_app-action }| = i_name.
        rs = ls_app.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD create_lp_app.
    DATA(ls_app) = app_of( i_name ).
    IF ls_app IS INITIAL.
      r = fail( `ERROR: app not in the input` ).
      RETURN.
    ENDIF.
    IF p_facnac IS INITIAL.
      r = fail( `ERROR: P_FACNAC (package for launchpad content, Standard ABAP) is empty` ).
      RETURN.
    ENDIF.
    " the catalog first
    SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_app-catalog INTO @DATA(lv_catalog).
    IF sy-subrc <> 0 AND p_newcat = abap_false.
      r = fail( |ERROR: catalog { ls_app-catalog } missing (option "create if missing" is off)| ).
      RETURN.
    ELSEIF sy-subrc <> 0 AND i_test = abap_false.
      DATA(lv_catalog_result) = create_catalog( i_name = ls_app-catalog i_test = abap_false ).
      IF mv_failed = abap_true.
        r = fail( |ERROR: catalog { ls_app-catalog }: { lv_catalog_result }| ).
        RETURN.
      ENDIF.
    ENDIF.
    DATA(lv_icf) = |/sap/bc/ui5_ui5/sap/{ to_lower( ls_app-bsp ) }|.
    IF i_test = abap_true.
      r = |Create UIAD { ls_app-ui5_app_id } ({ lv_icf }) in { p_facnac } (launchpad API), | &&
          |{ rec( i_object = 'UIAD' i_name = '' i_default = p_facnac i_test = abap_true ) }|.
      RETURN.
    ENDIF.
    TRY.
        DATA(lo_writer) = cl_sui_tm_api_factory=>get_writer_instance( ).
        lo_writer->clear_buffer( ).
        " stable IDs (same catalog, semantic object and action = same IDs): after an uninstall and a
        " new deployment, business catalogs that reference the app (tile, target mapping) work again
        DATA(lv_key)     = |{ ls_app-catalog }\|{ ls_app-semantic_object }\|{ ls_app-action }|.
        DATA(lv_new_id)  = CONV /ui2/ad_mm_app_id( stable_id( lv_key ) ).
        DATA(lv_tile_id) = CONV /ui2/ad_mm_tile_id( stable_id( |{ lv_key }\|TILE| ) ).
        lo_writer->add_new_app_ui5(
          iv_app_id   = lv_new_id
          is_app_data = VALUE #( cat_id              = ls_app-catalog
                                 sem_obj             = ls_app-semantic_object
                                 sem_act             = ls_app-action
                                 ui5_app_id          = ls_app-ui5_app_id
                                 icf_path            = lv_icf
                                 form_factor_desktop = abap_true
                                 form_factor_tablet  = abap_true
                                 add_params_allowed  = 'A' )
          it_tile     = VALUE #( ( tile_id      = lv_tile_id
                                   default_tile = abap_true
                                   tile_type    = 'S'
                                   text_table   = VALUE #( FOR ls_text IN ls_app-texts
                                                           ( langu         = ls_text-langu
                                                             tile_title    = ls_text-title
                                                             tile_subtitle = ls_text-subtitle ) ) ) ) ).
        lo_writer->write_to_database( iv_package                  = p_facnac
                                      iv_transport                = p_trkorr
                                      iv_transport_selection_mode = 'NO_TRANSPORT_SELECTION'
                                      iv_do_data_base_commit      = abap_true ).
        SELECT SINGLE app_id FROM sui_tm_mm_app
          WHERE cat_id = @ls_app-catalog AND sem_obj = @ls_app-semantic_object AND sem_act = @ls_app-action
          INTO @DATA(lv_app_id).
        IF sy-subrc <> 0.
          r = fail( `ERROR: written, but not found afterwards` ).
          RETURN.
        ENDIF.
        r = |Created UIAD { lv_app_id } in { p_facnac }, | &&
            |{ rec( i_object = 'UIAD' i_name = lv_app_id i_default = p_facnac ) }{ app_index( ls_app-bsp ) }|.
      CATCH cx_root INTO DATA(lx_error).
        r = fail( |ERROR: { exception_text( lx_error ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD create_su24.
    READ TABLE ms_content-su24 INTO DATA(ls_su24)
         WITH KEY object = CONV string( i_object ) name = CONV string( i_name ).
    IF sy-subrc <> 0.
      r = fail( `ERROR: SU24 values not in the input` ).
      RETURN.
    ENDIF.
    SELECT SINGLE * FROM usobhash
      WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @i_name
      INTO @DATA(ls_hash).
    IF sy-subrc <> 0.
      r = fail( `ERROR: no USOBHASH entry (activate the service binding first)` ).
      RETURN.
    ENDIF.

    DATA lr_x TYPE REF TO cl_su2x_api=>tt_usobx_c.
    DATA lr_t TYPE REF TO cl_su2x_api=>tt_usobt_c.
    CREATE DATA lr_x.
    CREATE DATA lr_t.
    DATA(lv_values) = 0.
    " objects of the application that are not in the input stay as they are
    SELECT * FROM usobx_c WHERE name = @ls_hash-name AND type = @ls_hash-type INTO TABLE @DATA(lt_x_db).
    SELECT * FROM usobt_c WHERE name = @ls_hash-name AND type = @ls_hash-type INTO TABLE @DATA(lt_t_db).
    LOOP AT lt_x_db INTO DATA(ls_x_db).
      CHECK NOT line_exists( ls_su24-authorizations[ object = CONV string( ls_x_db-object ) ] ).
      INSERT ls_x_db INTO TABLE lr_x->*.
      INSERT LINES OF VALUE cl_su2x_api=>tt_usobt_c( FOR ls_t IN lt_t_db WHERE ( object = ls_x_db-object ) ( ls_t ) )
             INTO TABLE lr_t->*.
    ENDLOOP.
    LOOP AT ls_su24-authorizations INTO DATA(ls_auth).
      INSERT VALUE usobx_c( name = ls_hash-name type = ls_hash-type object = ls_auth-object
                            okflag = ls_auth-okflag modifier = sy-uname moddate = sy-datum modtime = sy-uzeit )
             INTO TABLE lr_x->*.
      LOOP AT ls_auth-fields INTO DATA(ls_field).
        IF ls_field-values IS INITIAL.
          INSERT VALUE usobt_c( name = ls_hash-name type = ls_hash-type object = ls_auth-object
                                field = ls_field-field modifier = sy-uname moddate = sy-datum modtime = sy-uzeit )
                 INTO TABLE lr_t->*.
        ENDIF.
        LOOP AT ls_field-values INTO DATA(lv_value).
          INSERT VALUE usobt_c( name = ls_hash-name type = ls_hash-type object = ls_auth-object
                                field = ls_field-field low = lv_value
                                modifier = sy-uname moddate = sy-datum modtime = sy-uzeit )
                 INTO TABLE lr_t->*.
          lv_values += 1.
        ENDLOOP.
      ENDLOOP.
    ENDLOOP.
    DATA(lv_sush) = |{ ls_hash-name }{ ls_hash-type }|.
    IF i_test = abap_true.
      r = |Write { lines( lr_x->* ) } object(s), { lv_values } value(s) for hash { ls_hash-name } | &&
          |(SU24 API), { rec( i_object = 'SUSH' i_name = lv_sush i_test = abap_true ) }|.
      RETURN.
    ENDIF.

    TRY.
        DATA(lo_api) = NEW cl_su2x_api( id_silent = abap_true id_trkorr_su24 = p_trkorr ).
        DATA(lt_appl) = VALUE usobkey_t( ( name = ls_hash-name type = ls_hash-type ) ).
        " replace: lr_x/lr_t hold the complete target state of the application. The merge mode
        " drops an application whose check flags stay the same (only default values change)
        lo_api->su24_set_data_buf( it_appl      = lt_appl
                                   ir_t_usobx_c = lr_x
                                   ir_t_usobt_c = lr_t
                                   id_chg_mode  = 'R' ).
        DATA lt_log TYPE bapiret2_t.
        DATA(lv_rc) = lo_api->su2x_write_buffer_to_db( EXPORTING id_trkorr = p_trkorr
                                                                 id_area   = 'SU24'
                                                       IMPORTING et_log    = lt_log ).
        COMMIT WORK.
        DATA(lv_messages) = ``.
        LOOP AT lt_log INTO DATA(ls_log) WHERE type CA 'EAX'.
          lv_messages = |{ lv_messages } { ls_log-message }|.
        ENDLOOP.
        SELECT SINGLE @abap_true FROM usobx_c WHERE name = @ls_hash-name AND type = @ls_hash-type
          INTO @DATA(lv_written).
        DATA(lt_still) = su24_diff( is_su24 = ls_su24 i_name = ls_hash-name i_type = ls_hash-type ).
        r = COND #( WHEN lv_written = abap_true AND lt_still IS NOT INITIAL
                      THEN fail( |ERROR: SU24 still differs: { concat_lines_of( table = lt_still sep = `, ` ) }:{ lv_messages }| )
                    WHEN lv_written = abap_true
                      THEN |Written:{ lines( lr_x->* ) } object(s), { lv_values } value(s), | &&
                           |{ rec( i_object = 'SUSH' i_name = lv_sush ) }|
                    ELSE fail( |ERROR: SU24 API returned { lv_rc }:{ lv_messages }| ) ).
      CATCH cx_root INTO DATA(lx_error).
        r = fail( |ERROR: { lx_error->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD delete_app.
    DATA(ls_app) = app_of( i_name ).
    SELECT SINGLE app_id FROM sui_tm_mm_app
      WHERE cat_id = @ls_app-catalog AND sem_obj = @ls_app-semantic_object AND sem_act = @ls_app-action
      INTO @DATA(lv_app_id).
    IF sy-subrc <> 0.
      r = `Gone already`.
      RETURN.
    ENDIF.
    DATA(lv_rec) = rec( i_object = 'UIAD' i_name = lv_app_id i_test = i_test ).
    IF i_test = abap_true.
      r = |Delete UIAD { lv_app_id } (launchpad API), { lv_rec }|.
      RETURN.
    ENDIF.
    TRY.
        DATA(lo_app) = cl_sui_tm_api_factory=>get_modifier_instance( ).
        lo_app->clear_buffer( ).
        lo_app->delete_app( VALUE #( app_id = lv_app_id ) ).
        lo_app->write_to_database( iv_package                  = cl_sui_tm_api_factory=>get_package( iv_app_id = lv_app_id )
                                   iv_transport                = p_trkorr
                                   iv_transport_selection_mode = 'NO_TRANSPORT_SELECTION'
                                   iv_do_data_base_commit      = abap_true ).
        r = |Deleted UIAD { lv_app_id }, { lv_rec }|.
      CATCH cx_root INTO DATA(lx_app).
        r = fail( |ERROR: app { lv_app_id }: { exception_text( lx_app ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD delete_su24.
    SELECT SINGLE h~name, h~type FROM usobhash AS h
      INNER JOIN usobx_c AS x ON x~name = h~name AND x~type = h~type
      WHERE h~pgmid = 'R3TR' AND h~object = @i_object AND h~obj_name = @i_name
      INTO @DATA(ls_key).
    IF sy-subrc <> 0.
      r = `Gone already`.
      RETURN.
    ENDIF.
    DATA(lv_rec) = rec( i_object = 'SUSH' i_name = |{ ls_key-name }{ ls_key-type }| i_test = i_test ).
    IF i_test = abap_true.
      r = |Delete SU24 values of hash { ls_key-name } (SU24 API), { lv_rec }|.
      RETURN.
    ENDIF.
    TRY.
        DATA(lo_su24) = NEW cl_su2x_api( id_silent = abap_true id_trkorr_su24 = p_trkorr ).
        DATA(lv_errors) = ``.
        LOOP AT lo_su24->su2x_delete_appl_su24( VALUE #( name = ls_key-name type = ls_key-type ) )
             INTO DATA(ls_log) WHERE type CA 'EAX'.
          lv_errors = |{ lv_errors } { ls_log-message }|.
        ENDLOOP.
        COMMIT WORK.
        r = COND #( WHEN lv_errors IS INITIAL THEN |Deleted, { lv_rec }| ELSE fail( |ERROR:{ lv_errors }| ) ).
      CATCH cx_root INTO DATA(lx_su24).
        r = fail( |ERROR: { exception_text( lx_su24 ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD delete_catalog.
    SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @i_name INTO @DATA(lv_catalog).
    IF sy-subrc <> 0.
      r = `Gone already`.
      RETURN.
    ENDIF.
    DATA(lv_rec) = rec( i_object = 'UIAC' i_name = lv_catalog i_test = i_test ).
    IF i_test = abap_true.
      r = |Delete UIAC { lv_catalog } (launchpad API), { lv_rec }|.
      RETURN.
    ENDIF.
    TRY.
        DATA(lo_catalog) = cl_sui_tm_api_factory=>get_cat_modifier_instance( ).
        lo_catalog->clear_buffer( ).
        lo_catalog->delete_catalog( VALUE #( id = lv_catalog ) ).
        lo_catalog->write_to_database( iv_package                  = cl_sui_tm_api_factory=>get_package( iv_cat_id = lv_catalog )
                                       iv_transport                = p_trkorr
                                       iv_transport_selection_mode = 'NO_TRANSPORT_SELECTION'
                                       iv_do_data_base_commit      = abap_true ).
        r = |Deleted, { lv_rec }|.
      CATCH cx_root INTO DATA(lx_catalog).
        r = fail( |ERROR: catalog { lv_catalog }: { exception_text( lx_catalog ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD role_exists.
    SELECT SINGLE @abap_true FROM agr_define WHERE agr_name = @p_role INTO @r.
  ENDMETHOD.


  METHOD su24_diff.
    " objects of the input whose check indicator or field values differ from SU24 of the application
    " (objects that are only in SU24 are not compared - they stay)
    LOOP AT is_su24-authorizations INTO DATA(ls_auth).
      DATA(lv_object) = CONV xuobject( ls_auth-object ).
      SELECT SINGLE okflag FROM usobx_c WHERE name = @i_name AND type = @i_type AND object = @lv_object
        INTO @DATA(lv_okflag).
      IF sy-subrc <> 0 OR lv_okflag <> ls_auth-okflag.
        APPEND |{ ls_auth-object } (check indicator)| TO rt.
        CONTINUE.
      ENDIF.
      SELECT field, low FROM usobt_c WHERE name = @i_name AND type = @i_type AND object = @lv_object
        INTO TABLE @DATA(lt_db).
      DATA lt_input LIKE lt_db.
      CLEAR lt_input.
      LOOP AT ls_auth-fields INTO DATA(ls_field).
        IF ls_field-values IS INITIAL.
          APPEND VALUE #( field = ls_field-field ) TO lt_input.
        ENDIF.
        LOOP AT ls_field-values INTO DATA(lv_value).
          APPEND VALUE #( field = ls_field-field low = lv_value ) TO lt_input.
        ENDLOOP.
      ENDLOOP.
      SORT: lt_db BY field low, lt_input BY field low.
      DELETE ADJACENT DUPLICATES FROM: lt_db COMPARING field low, lt_input COMPARING field low.
      IF lt_db <> lt_input.
        DATA(lt_fields) = VALUE string_table( FOR ls_i IN lt_input ( CONV #( ls_i-field ) ) ).
        APPEND LINES OF VALUE string_table( FOR ls_d IN lt_db ( CONV #( ls_d-field ) ) ) TO lt_fields.
        SORT lt_fields.
        DELETE ADJACENT DUPLICATES FROM lt_fields.
        LOOP AT lt_fields INTO DATA(lv_field).
          DATA(lv_db_values) = concat_lines_of( table = VALUE string_table(
                                 FOR ls_d2 IN lt_db WHERE ( field = lv_field ) ( |'{ ls_d2-low }'| ) ) sep = ` ` ).
          DATA(lv_in_values) = concat_lines_of( table = VALUE string_table(
                                 FOR ls_i2 IN lt_input WHERE ( field = lv_field ) ( |'{ ls_i2-low }'| ) ) sep = ` ` ).
          CHECK lv_db_values <> lv_in_values.
          APPEND |{ ls_auth-object }-{ lv_field } ({ lv_db_values } -> { lv_in_values })| TO rt.
        ENDLOOP.
      ENDIF.
      CLEAR lv_okflag.
    ENDLOOP.
  ENDMETHOD.


  METHOD sap_role.
    " roles of SAP (SAP_*, SAP namespaces) are copied before they are changed - never extended here
    r = xsdbool( p_role CP 'SAP_*' OR p_role CP '/SAP*' ).
  ENDMETHOD.


  METHOD menu_nodes.
    " menu nodes of P_ROLE for the technical catalogs of the content
    LOOP AT ms_content-catalogs INTO DATA(ls_cat).
      DATA(lv_cat_pattern) = |X-SAP-UI2-CATALOGPAGE:{ ls_cat-id }%|.
      SELECT object_id FROM agr_buffi WHERE agr_name = @p_role AND url LIKE @lv_cat_pattern
        INTO TABLE @DATA(lt_ids).
      APPEND LINES OF VALUE string_table( FOR lv_id IN lt_ids ( CONV #( lv_id ) ) ) TO rt.
    ENDLOOP.
  ENDMETHOD.


  METHOD open_fields.
    " fields of active authorizations without a value (object-field) and organizational levels
    " without a value - nothing is filled with *
    SELECT DISTINCT object, field FROM agr_1251
      WHERE agr_name = @p_role AND deleted = @space AND low = @space AND high = @space
      ORDER BY object, field
      INTO TABLE @DATA(lt_fields).
    rt = VALUE #( FOR ls_f IN lt_fields ( |{ ls_f-object }-{ ls_f-field }| ) ).
    SELECT DISTINCT varbl FROM agr_1252
      WHERE agr_name = @p_role AND low = @space AND high = @space
      ORDER BY varbl
      INTO TABLE @DATA(lt_orgs).
    APPEND LINES OF VALUE string_table( FOR lv_org IN lt_orgs ( |org level { lv_org-varbl }| ) ) TO rt.
  ENDMETHOD.


  METHOD role_by_deployer.
    " only a role this report created is deleted on uninstall (comment line 1; earlier
    " versions of the tool wrote other texts)
    SELECT SINGLE @abap_true FROM agr_texts
      WHERE agr_name = @p_role AND line = '00001'
        AND ( text = @c_role_mark
           OR text = 'Created by ZAIK_INSTALL_AND_REPAIR (Basis steps)'
           OR text = 'Created by ZPRC_INSTALL_AND_REPAIR_KIT (Basis steps)' )
      INTO @r.
  ENDMETHOD.


  METHOD role_missing_catalogs.
    " technical catalogs of the content that exist but are not yet in the menu of P_ROLE
    LOOP AT ms_content-catalogs INTO DATA(ls_catalog).
      SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_catalog-id INTO @DATA(lv_id).
      CHECK sy-subrc = 0.
      DATA(lv_pattern) = |X-SAP-UI2-CATALOGPAGE:{ ls_catalog-id }%|.
      SELECT SINGLE @abap_true FROM agr_buffi WHERE agr_name = @p_role AND url LIKE @lv_pattern
        INTO @DATA(lv_in_menu).
      IF sy-subrc <> 0.
        APPEND ls_catalog-id TO rt.
      ENDIF.
      CLEAR: lv_id, lv_in_menu.
    ENDLOOP.
  ENDMETHOD.


  METHOD user.
    r = COND #( WHEN p_user IS INITIAL THEN sy-uname ELSE p_user ).
  ENDMETHOD.


  METHOD return_errors.
    LOOP AT it_return INTO DATA(ls_return) WHERE type CA 'EAX'.
      r = |{ r } / { ls_return-message }|.
    ENDLOOP.
  ENDMETHOD.


  METHOD create_role.
    DATA(lt_missing) = role_missing_catalogs( ).
    DATA(lv_record) = COND string( WHEN p_rltrk IS NOT INITIAL THEN |, record in { p_rltrk }|
                                   ELSE `, not recorded (no request)` ).
    IF i_test = abap_true.
      r = |Role { p_role }: create if missing, catalog(s) { concat_lines_of( table = lt_missing sep = `, ` ) } | &&
          |into the menu, SU24 authorizations merged (no *), generate profile{ lv_record }|.
      RETURN.
    ENDIF.
    DATA lt_return TYPE bapirettab.

    IF role_exists( ) = abap_false.
      IF p_newrol = abap_false.
        r = fail( |ERROR: role { p_role } missing (option "create if missing" is off)| ).
        RETURN.
      ENDIF.
      DATA(lv_text) = COND string( WHEN p_rolds IS NOT INITIAL THEN condense( p_rolds )
                                   ELSE |Launchpad apps: { concat_lines_of( table = VALUE string_table(
                                          FOR ls_c IN ms_content-catalogs ( ls_c-id ) ) sep = `, ` ) }| ).
      CALL FUNCTION 'PRGN_RFC_CREATE_AGR_MULTIPLE'
        EXPORTING
          activity_group      = p_role
          activity_group_text = CONV agr_title( lv_text )
          comment_text_line_1 = c_role_mark
          no_dialog           = abap_true
          request             = p_rltrk
        TABLES
          return              = lt_return
        EXCEPTIONS
          OTHERS              = 1.
      IF sy-subrc <> 0.
        r = fail( |ERROR: role not created ({ sy-subrc }){ return_errors( lt_return ) }| ).
        RETURN.
      ENDIF.
      COMMIT WORK.
    ENDIF.

    " PFCG takes the services of a catalog from the UI5 application index: after a new deployment
    " it may not be calculated yet (periodic job) - calculate it for the apps of the content
    LOOP AT ms_content-apps INTO DATA(ls_app) WHERE bsp IS NOT INITIAL.
      DATA(lv_bsp) = to_upper( ls_app-bsp ).
      SELECT SINGLE @abap_true FROM o2appl WHERE applname = @lv_bsp INTO @DATA(lv_bsp_exists).
      CHECK sy-subrc = 0.
      SELECT SINGLE @abap_true FROM /ui5/appidx WHERE bsp_appl_name = @lv_bsp INTO @DATA(lv_indexed).
      IF sy-subrc <> 0.
        SUBMIT /ui5/app_index_calculate WITH p_repo = lv_bsp EXPORTING LIST TO MEMORY AND RETURN.
        CALL FUNCTION 'LIST_FREE_MEMORY'.
      ENDIF.
      CLEAR: lv_bsp_exists, lv_indexed.
    ENDLOOP.

    " catalogs into the menu; for catalogs already there the apps are calculated again (an earlier
    " run may have added the catalog before the application index or SU24 existed)
    DATA(lt_nodes) = menu_nodes( ).
    IF lt_missing IS NOT INITIAL OR lt_nodes IS NOT INITIAL.
      cl_pfcg_menu_modify=>retrieve_for_update( EXPORTING iv_role   = p_role
                                                IMPORTING er_role   = DATA(lo_menu)
                                                          et_return = lt_return ).
      IF lo_menu IS NOT BOUND.
        r = fail( |ERROR: role menu not changeable{ return_errors( lt_return ) }| ).
        RETURN.
      ENDIF.
      LOOP AT lt_nodes INTO DATA(lv_node).
        lo_menu->update_appl_for_group( EXPORTING iv_object_id      = CONV #( lv_node )
                                                  iv_calculate_apps = abap_true
                                        IMPORTING et_return         = DATA(lt_update) ).
        " "data not changed" (S#302) is fine; errors are reported below
        APPEND LINES OF VALUE bapirettab( FOR ls_u IN lt_update WHERE ( type = 'E' OR type = 'A' ) ( ls_u ) )
          TO lt_return.
      ENDLOOP.
      LOOP AT lt_missing INTO DATA(lv_catalog).
        " menu text (required): catalog title in the logon language, else English, else the ID
        DATA(lv_node_text) = VALUE #( ms_content-catalogs[ id = lv_catalog ]-titles[ langu = sy-langu ]-title
                                      DEFAULT VALUE #( ms_content-catalogs[ id = lv_catalog ]-titles[ langu = 'E' ]-title
                                                       DEFAULT lv_catalog ) ).
        lo_menu->menu_add_application_group(
          EXPORTING iv_node_text      = CONV #( lv_node_text )
                    iv_url_type       = 'CAT_PROVIDER'
                    iv_url            = CONV #( |X-SAP-UI2-CATALOGPAGE:{ lv_catalog }?AUTH_DEFAULTS=X&DEST_FES=| )
                    iv_calculate_apps = abap_true
          IMPORTING et_return         = DATA(lt_add) ).
        APPEND LINES OF lt_add TO lt_return.
      ENDLOOP.
      IF p_rltrk IS NOT INITIAL.
        DATA(lv_request) = p_rltrk.
        TRY.
            lo_menu->role_add_to_request( EXPORTING iv_no_dialog = abap_true
                                          IMPORTING et_return    = DATA(lt_request)
                                          CHANGING  cv_request   = lv_request ).
            APPEND LINES OF lt_request TO lt_return.
          CATCH cx_root INTO DATA(lx_request).
            APPEND VALUE #( type = 'E' message = lx_request->get_text( ) ) TO lt_return.
        ENDTRY.
      ENDIF.
      cl_pfcg_menu_modify=>save( IMPORTING et_return = DATA(lt_save) ).
      APPEND LINES OF lt_save TO lt_return.
      COMMIT WORK.
    ENDIF.

    generate_role( IMPORTING e_rc = DATA(lv_generate_rc) et_return = DATA(lt_generate) ).
    APPEND LINES OF lt_generate TO lt_return.

    DATA(lt_still_missing) = role_missing_catalogs( ).
    SELECT SINGLE profile FROM agr_1016 WHERE agr_name = @p_role INTO @DATA(lv_profile).
    DATA(lv_has_profile) = xsdbool( sy-subrc = 0 ).
    SELECT COUNT(*) FROM agr_1251 WHERE agr_name = @p_role AND deleted = @space INTO @DATA(lv_values).
    DATA(lt_open) = open_fields( ).
    r = COND #( WHEN lt_still_missing IS INITIAL AND lv_has_profile = abap_true
                  THEN |Role { p_role }: catalog(s) in the menu, { lv_values } authorization value(s), | &&
                       |profile { lv_profile }{ lv_record }| &&
                       COND string( WHEN lt_open IS NOT INITIAL
                                    THEN |; open field(s) { concat_lines_of( table = lt_open sep = `, ` ) } | &&
                                         |- no authorization until maintained in PFCG| )
                ELSE fail( |ERROR: role { p_role } incomplete (catalogs missing: | &&
                     |{ concat_lines_of( table = lt_still_missing sep = `, ` ) }; profile: { lv_profile }; | &&
                     |generation rc { lv_generate_rc }){ return_errors( lt_return ) }| ) ).
  ENDMETHOD.


  METHOD generate_role.
    " authorizations from the menu (SU24 default values of the services) merged with the existing
    " ones - values maintained in PFCG stay. No * anywhere: a field without a default value stays
    " open for the role administration (e.g. which processes). Profile generated.
    CALL FUNCTION 'PRGN_AUTO_GENERATE_PROFILE_NEW'
      EXPORTING
        activity_group              = p_role
        no_dialog                   = abap_true
        rebuild_auth_data           = 'M'
        org_levels_with_star        = abap_false
        fill_empty_fields_with_star = abap_false
        generate_profile            = abap_true
        request                     = p_rltrk
      TABLES
        return                      = et_return
      EXCEPTIONS
        OTHERS                      = 1.
    e_rc = sy-subrc.
    COMMIT WORK.
  ENDMETHOD.


  METHOD remove_menu.
    " role of another origin (detect_uninstall_basis): the catalog nodes of the content leave the
    " menu, the authorizations are merged again (those of the catalogs become inactive), the role stays
    DATA(lv_record) = COND string( WHEN p_rltrk IS NOT INITIAL THEN |, record in { p_rltrk }|
                                   ELSE `, not recorded (no request)` ).
    DATA(lt_nodes) = menu_nodes( ).
    IF i_test = abap_true.
      r = |Remove { lines( lt_nodes ) } catalog node(s) from the menu of { p_role }, merge authorizations, | &&
          |generate profile - the role stays (PFCG API){ lv_record }|.
      RETURN.
    ENDIF.
    DATA lt_return TYPE bapirettab.
    cl_pfcg_menu_modify=>retrieve_for_update( EXPORTING iv_role   = p_role
                                              IMPORTING er_role   = DATA(lo_menu)
                                                        et_return = lt_return ).
    IF lo_menu IS NOT BOUND.
      r = fail( |ERROR: role menu not changeable{ return_errors( lt_return ) }| ).
      RETURN.
    ENDIF.
    LOOP AT lt_nodes INTO DATA(lv_node).
      lo_menu->menu_delete_node( EXPORTING iv_object_id = CONV #( lv_node )
                                 IMPORTING et_return    = DATA(lt_delete) ).
      APPEND LINES OF lt_delete TO lt_return.
    ENDLOOP.
    IF p_rltrk IS NOT INITIAL.
      DATA(lv_request) = p_rltrk.
      TRY.
          lo_menu->role_add_to_request( EXPORTING iv_no_dialog = abap_true
                                        IMPORTING et_return    = DATA(lt_request)
                                        CHANGING  cv_request   = lv_request ).
          APPEND LINES OF lt_request TO lt_return.
        CATCH cx_root INTO DATA(lx_request).
          APPEND VALUE #( type = 'E' message = lx_request->get_text( ) ) TO lt_return.
      ENDTRY.
    ENDIF.
    cl_pfcg_menu_modify=>save( IMPORTING et_return = DATA(lt_save) ).
    APPEND LINES OF lt_save TO lt_return.
    COMMIT WORK.
    generate_role( IMPORTING e_rc = DATA(lv_generate_rc) et_return = DATA(lt_generate) ).
    APPEND LINES OF lt_generate TO lt_return.
    r = COND #( WHEN menu_nodes( ) IS INITIAL AND role_exists( ) = abap_true
                  THEN |Catalog node(s) removed from the menu of { p_role }, authorizations merged | &&
                       |(generation rc { lv_generate_rc }){ lv_record }|
                ELSE fail( |ERROR: catalog node(s) still in the menu of { p_role }{ return_errors( lt_return ) }| ) ).
  ENDMETHOD.


  METHOD delete_role.
    " only a role this report created (detect_uninstall_basis); with its assignments and profile
    DATA(lv_record) = COND string( WHEN p_rltrk IS NOT INITIAL THEN |, record in { p_rltrk }|
                                   ELSE `, not recorded (no request)` ).
    IF i_test = abap_true.
      r = |Delete role { p_role } incl. user assignments and profile (PFCG API){ lv_record }|.
      RETURN.
    ENDIF.
    DATA lv_error TYPE c LENGTH 1.
    CALL FUNCTION 'PRGN_ACTIVITY_GROUP_DELETE'
      EXPORTING
        activity_group = p_role
        show_dialog    = abap_false
        request        = p_rltrk
      IMPORTING
        error_flag     = lv_error
      EXCEPTIONS
        OTHERS         = 1.
    DATA(lv_rc) = sy-subrc.
    COMMIT WORK.
    r = COND #( WHEN role_exists( ) = abap_false AND lv_rc = 0 AND lv_error IS INITIAL
                  THEN |Role { p_role } deleted{ lv_record }|
                ELSE fail( |ERROR: role { p_role } not deleted (rc { lv_rc }, flag { lv_error })| ) ).
  ENDMETHOD.


  METHOD app_chips.
    " IDs of the catalog chips (tile, target mapping) of the apps of the content in their technical
    " catalog: target mapping <app ID>_TM, tile with the stable tile ID of create_lp_app
    LOOP AT ms_content-apps INTO DATA(ls_app).
      DATA(lv_prefix) = |X-SAP-UI2-PAGE:X-SAP-UI2-CATALOGPAGE:{ ls_app-catalog }:|.
      DATA(lv_key)    = |{ ls_app-catalog }\|{ ls_app-semantic_object }\|{ ls_app-action }|.
      SELECT SINGLE app_id FROM sui_tm_mm_app
        WHERE cat_id = @ls_app-catalog AND sem_obj = @ls_app-semantic_object AND sem_act = @ls_app-action
        INTO @DATA(lv_app_id).
      IF sy-subrc = 0.
        APPEND |{ lv_prefix }{ lv_app_id }_TM| TO rt.
      ENDIF.
      APPEND |{ lv_prefix }{ stable_id( lv_key ) }_TM| TO rt.
      APPEND |{ lv_prefix }{ stable_id( |{ lv_key }\|TILE| ) }| TO rt.
      CLEAR lv_app_id.
    ENDLOOP.
    SORT rt.
    DELETE ADJACENT DUPLICATES FROM rt.
  ENDMETHOD.


  METHOD fill_bcat.
    " business catalog P_BCAT in the customizing layer of THIS client: one reference per tile and
    " target mapping of the technical catalog(s); references to apps that no longer exist are removed,
    " other entries stay. Uninstall (I_UNINST): the references to the apps of the content (all
    " references to the technical catalog(s) if the content has no apps) go as well. SAP's page
    " builder API (/UI2/CL_PB_API_CATALOG_PUB) with transport recording off: LOCAL, not transported
    " - repeat in every client. Reference IDs are stable (same business catalog and app = same ID).
    " Empty result: nothing to do
    DATA lt_chip  TYPE /ui2/if_pb_api_catalog_extend=>tp_t_chip.
    DATA lt_title TYPE /ui2/if_pb_api_catalog_extend=>tp_t_langu_title.
    DATA lv_added   TYPE i.
    DATA lv_removed TYPE i.
    DATA(lv_page) = |X-SAP-UI2-CATALOGPAGE:{ p_bcat }|.
    SELECT SINGLE @abap_true FROM /ui2/pb_c_pagem WHERE id = @lv_page INTO @DATA(lv_exists).
    IF lv_exists = abap_false AND ( i_uninst = abap_true OR p_newbct = abap_false ).
      RETURN.
    ENDIF.
    DATA(lt_app_chips) = COND string_table( WHEN i_uninst = abap_true THEN app_chips( ) ).
    TRY.
        DATA(lo_bcat) = NEW /ui2/cl_pb_api_catalog_pub( i_catalog_id = lv_page i_is_read_only = abap_false ).
        IF lv_exists = abap_true.
          lo_bcat->/ui2/if_pb_api_catalog_extend~get_chips_cust( IMPORTING et_chip        = lt_chip
                                                                           et_langu_title = lt_title ).
        ELSE.
          lt_title = VALUE #( ( langu = sy-langu title = condense( CONV string( p_bcat ) ) ) ).
        ENDIF.
        LOOP AT ms_content-catalogs INTO DATA(ls_catalog).
          DATA(lv_tech)   = |X-SAP-UI2-CATALOGPAGE:{ ls_catalog-id }|.
          DATA(lv_prefix) = |X-SAP-UI2-PAGE:{ lv_tech }:|.
          SELECT id, basechipid FROM /ui2/pb_c_chip WHERE parentid = @lv_tech INTO TABLE @DATA(lt_tech).
          LOOP AT lt_chip INTO DATA(ls_chip) WHERE ref_chip_id CP |{ lv_prefix }*|.
            IF NOT line_exists( lt_tech[ id = ls_chip-ref_chip_id ] )
            OR ( i_uninst = abap_true AND ( ms_content-apps IS INITIAL
                                            OR line_exists( lt_app_chips[ table_line = ls_chip-ref_chip_id ] ) ) ).
              DELETE TABLE lt_chip FROM ls_chip.
              lv_removed += 1.
            ENDIF.
          ENDLOOP.
          CHECK i_uninst = abap_false.
          LOOP AT lt_tech INTO DATA(ls_tech).
            CHECK NOT line_exists( lt_chip[ ref_chip_id = CONV string( ls_tech-id ) ] ).
            DATA(lv_id) = stable_id( |{ lv_page }\|{ ls_tech-id }| ).
            IF lv_id IS INITIAL.
              lv_id = cl_system_uuid=>create_uuid_c32_static( ).
            ENDIF.
            INSERT VALUE #( id           = |X-SAP-UI2-PAGE:{ lv_page }:{ lv_id }|
                            base_chip_id = ls_tech-basechipid
                            ref_chip_id  = ls_tech-id ) INTO TABLE lt_chip.
            lv_added += 1.
          ENDLOOP.
        ENDLOOP.
        IF lv_added = 0 AND lv_removed = 0.
          RETURN.
        ENDIF.
        r = |Business catalog { p_bcat }{ COND string( WHEN lv_exists = abap_false THEN ` (new)` ) }: | &&
            |{ lv_added } reference(s) to add, { lv_removed } to remove - LOCAL in client { sy-mandt }, | &&
            |not transported|.
        IF i_test = abap_true.
          RETURN.
        ENDIF.
        lo_bcat->/ui2/if_pb_api_catalog_extend~modify_cust( it_chip              = lt_chip
                                                            it_langu_title       = lt_title
                                                            iv_transport_enabled = abap_false ).
        COMMIT WORK.
        r = |Business catalog { p_bcat }{ COND string( WHEN lv_exists = abap_false THEN ` created` ) }: | &&
            |{ lv_added } reference(s) added, { lv_removed } removed - LOCAL in client { sy-mandt }, | &&
            |not transported|.
      CATCH cx_root INTO DATA(lx).
        r = fail( |ERROR business catalog { p_bcat }: { exception_text( lx ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD assign_role.
    DATA(lv_user) = user( ).
    IF i_test = abap_true.
      r = |Add role { p_role } to user { lv_user } (valid from today, other roles stay), clear launchpad cache|.
      RETURN.
    ENDIF.
    DATA lt_add          TYPE STANDARD TABLE OF str_agrs.
    DATA lt_unauthorized TYPE STANDARD TABLE OF str_agrs.
    DATA lt_enqueued     TYPE STANDARD TABLE OF str_agrs.
    DATA lt_not_existing TYPE STANDARD TABLE OF str_agrs.
    lt_add = VALUE #( ( agr_name = p_role uname = lv_user from_dat = sy-datum to_dat = '99991231' ) ).
    CALL FUNCTION 'PRGN_RFC_ADD_USERS'
      EXPORTING
        show_error_messages       = abap_false
      TABLES
        add_users_to_actgroups    = lt_add
        not_authorized            = lt_unauthorized
        enqueued                  = lt_enqueued
        not_existing              = lt_not_existing
      EXCEPTIONS
        central_user_maint_active = 1
        OTHERS                    = 2.
    DATA(lv_rc) = sy-subrc.
    COMMIT WORK.
    " user comparison for this role only (what PFUD does): profile into the user master
    SUBMIT rhautupd_new WITH s_agr    = p_role
                        WITH sr_prof  = abap_true
                        WITH sr_comp  = abap_true
                        WITH hr_mode  = abap_false
                        WITH show_err = abap_false
                        EXPORTING LIST TO MEMORY AND RETURN.
    CALL FUNCTION 'LIST_FREE_MEMORY'.
    " the launchpad caches the catalogs per user
    TRY.
        CALL METHOD ('/UI2/CL_CACHE_MANAGER')=>('INVALIDATE_CACHE')
          EXPORTING iv_all_users = abap_false iv_user = lv_user.
      CATCH cx_root.
    ENDTRY.

    SELECT SINGLE profile FROM agr_1016 WHERE agr_name = @p_role INTO @DATA(lv_profile).
    SELECT SINGLE @abap_true FROM agr_users
      WHERE agr_name = @p_role AND uname = @lv_user AND to_dat >= @sy-datum
      INTO @DATA(lv_assigned).
    SELECT SINGLE @abap_true FROM ust04 WHERE bname = @lv_user AND profile = @lv_profile
      INTO @DATA(lv_compared).
    r = COND #( WHEN lv_assigned = abap_true AND lv_compared = abap_true
                  THEN |Role { p_role } assigned to { lv_user }, profile { lv_profile } in the user master, cache cleared|
                WHEN lv_assigned = abap_true
                  THEN fail( |ERROR: role assigned, but profile { lv_profile } not in the user master (run PFUD)| )
                WHEN lv_rc = 1 THEN fail( `ERROR: central user administration active - assign in the CUA` )
                WHEN lt_unauthorized IS NOT INITIAL THEN fail( `ERROR: no authorization to assign the role` )
                WHEN lt_enqueued IS NOT INITIAL THEN fail( `ERROR: user or role locked` )
                WHEN lt_not_existing IS NOT INITIAL THEN fail( `ERROR: user or role does not exist` )
                ELSE fail( |ERROR: not assigned (rc { lv_rc })| ) ).
  ENDMETHOD.


  METHOD unassign_role.
    " removes every assignment of P_ROLE to P_USER (PRGN_USER_ASSIGNMENT_CHANGE, the function the
    " PFCG RFC functions call - without their message popup), then the user comparison
    DATA(lv_user) = user( ).
    IF i_test = abap_true.
      r = |Remove role { p_role } from user { lv_user } (other roles stay), user comparison, clear launchpad cache|.
      RETURN.
    ENDIF.
    DATA lt_delete       TYPE STANDARD TABLE OF str_agrs.
    DATA lt_unauthorized TYPE STANDARD TABLE OF str_agrs.
    DATA lt_enqueued     TYPE STANDARD TABLE OF str_agrs.
    DATA lt_not_existing TYPE STANDARD TABLE OF str_agrs.
    DATA lt_return       TYPE STANDARD TABLE OF bapiret2.
    SELECT agr_name, uname, from_dat, to_dat FROM agr_users
      WHERE agr_name = @p_role AND uname = @lv_user
      INTO CORRESPONDING FIELDS OF TABLE @lt_delete.
    IF lt_delete IS INITIAL.
      r = `Not assigned (nothing to do)`.
      RETURN.
    ENDIF.
    CALL FUNCTION 'PRGN_USER_ASSIGNMENT_CHANGE'
      EXPORTING
        show_error_messages = abap_false
      TABLES
        delete_users_from_actgroups = lt_delete
        not_authorized              = lt_unauthorized
        enqueued                    = lt_enqueued
        not_existing                = lt_not_existing
        it_bapiret2                 = lt_return
      EXCEPTIONS
        OTHERS                      = 1.
    DATA(lv_rc) = sy-subrc.
    COMMIT WORK.
    SUBMIT rhautupd_new WITH s_agr    = p_role
                        WITH sr_prof  = abap_true
                        WITH sr_comp  = abap_true
                        WITH hr_mode  = abap_false
                        WITH show_err = abap_false
                        EXPORTING LIST TO MEMORY AND RETURN.
    CALL FUNCTION 'LIST_FREE_MEMORY'.
    TRY.
        CALL METHOD ('/UI2/CL_CACHE_MANAGER')=>('INVALIDATE_CACHE')
          EXPORTING iv_all_users = abap_false iv_user = lv_user.
      CATCH cx_root.
    ENDTRY.
    SELECT SINGLE @abap_true FROM agr_users WHERE agr_name = @p_role AND uname = @lv_user
      INTO @DATA(lv_still).
    r = COND #( WHEN lv_still = abap_false AND lv_rc = 0 THEN |Role { p_role } removed from { lv_user }|
                WHEN lt_unauthorized IS NOT INITIAL THEN fail( `ERROR: no authorization to change the assignment` )
                WHEN lt_enqueued IS NOT INITIAL THEN fail( `ERROR: user or role locked` )
                ELSE fail( |ERROR: assignment not removed (rc { lv_rc }){ return_errors( CONV #( lt_return ) ) }| ) ).
  ENDMETHOD.


  METHOD catalog_references.
    " other catalog pages (business catalogs of the role administration) that reference tiles or
    " target mappings of the technical catalog I_CATALOG, as "name (count), ..."; with I_BROKEN only
    " references whose target is gone. Read-only, SAP's page builder tables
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


  METHOD app_index.
    " UI5 app index of the BSP application (SAP report), otherwise the launchpad may not find the app
    DATA(lv_bsp) = to_upper( i_bsp ).
    SELECT SINGLE @abap_true FROM o2appl WHERE applname = @lv_bsp INTO @DATA(lv_exists).
    CHECK sy-subrc = 0.
    TRY.
        SUBMIT /ui5/app_index_calculate WITH p_repo = lv_bsp EXPORTING LIST TO MEMORY AND RETURN.
        CALL FUNCTION 'LIST_FREE_MEMORY'.
        r = `; UI5 app index recalculated`.
      CATCH cx_root INTO DATA(lx_idx).
        r = fail( |; ERROR app index: { exception_text( lx_idx ) }| ).
    ENDTRY.
  ENDMETHOD.


  METHOD stable_id.
    " 32 hex characters like the IDs SAP generates, but always the same for the same key
    TRY.
        cl_abap_message_digest=>calculate_hash_for_char( EXPORTING if_algorithm  = 'MD5'
                                                                   if_data       = i_key
                                                         IMPORTING ef_hashstring = DATA(lv_hash) ).
        r = to_upper( lv_hash ).
      CATCH cx_abap_message_digest.
        CLEAR r.   " empty: the launchpad API generates random IDs
    ENDTRY.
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


  METHOD rec.
    " whether the change goes into the request: only if the package of the object (or the package it
    " will get) records changes - otherwise the APIs change the object without recording it
    DATA(lv_name) = CONV sobj_name( i_name ).
    SELECT SINGLE devclass FROM tadir WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @lv_name
      INTO @DATA(lv_package).
    IF sy-subrc <> 0.
      lv_package = i_default.
    ENDIF.
    IF lv_package IS NOT INITIAL.
      SELECT SINGLE korrflag FROM tdevc WHERE devclass = @lv_package INTO @DATA(lv_korrflag).
      IF sy-subrc = 0 AND lv_korrflag IS INITIAL.
        r = |not recorded (package { lv_package } records no changes)|.
        RETURN.
      ENDIF.
    ENDIF.
    r = COND #( WHEN i_test = abap_true THEN |record in { p_trkorr }| ELSE |recorded in { p_trkorr }| ).
  ENDMETHOD.


  METHOD tadir_exists.
    SELECT SINGLE @abap_true FROM tadir
      WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @i_name AND delflag = @space
      INTO @r.
  ENDMETHOD.


  METHOD explain.
    " per category: what happens, how it reaches other systems, long-term effect, reversible
    r = SWITCH #( i_category
      WHEN 'LP_CATALOG'    THEN `Creates the technical catalog (UIAC) with SAP's launchpad API CL_SUI_TM_CAT_WRITER in ` &&
                                `package P_FACNAC (Standard ABAP), recorded in P_TRKORR - a transport brings it to the ` &&
                                `follow-on systems. Never overwrites. Reversible: uninstall (or delete the UIAC).`
      WHEN 'CAT_MISSING'   THEN `Hint only: the technical catalog does not exist and "create if missing" is off. Create ` &&
                                `it (or switch the option on) - apps of it are not created before.`
      WHEN 'LP_BROKEN_REF' THEN `Hint only: business catalogs reference tiles or target mappings of the technical ` &&
                                `catalog that no longer exist (apps changed or created again with other IDs). Remove ` &&
                                `them in the Launchpad Content Manager and add the apps again, or run step Basis ` &&
                                `for P_BCAT.`
      WHEN 'LP_APP'        THEN `Creates the launchpad app descriptor item (UIAD: target mapping and tile) with ` &&
                                `SAP's launchpad API CL_SUI_TM_APP_WRITER in P_FACNAC, recorded in P_TRKORR. Only when ` &&
                                `the BSP exists; never overwrites. App and tile ID are derived from catalog, semantic ` &&
                                `object and action (MD5): a new deployment gets the same IDs, business catalogs keep ` &&
                                `working. Reversible: uninstall.`
      WHEN 'SU24_WAITING'  THEN `Hint only: the application has no hash yet (USOBHASH) - it appears when the service ` &&
                                `binding is activated; the next run writes the SU24 values.`
      WHEN 'SU24_MISSING'  THEN `Writes the SU24 default values of the application with SAP's SU24 API CL_SU2X_API ` &&
                                `incl. its consistency check, recorded in P_TRKORR. When no SU24 values exist yet. ` &&
                                `Long-term: PFCG proposes these values for every role with the application. ` &&
                                `Reversible: uninstall (or SU24).`
      WHEN 'SU24_UPDATE'   THEN `The input is the SU24 default of the application (delivered with it): for the ` &&
                                `objects of the input whose check indicator or values differ, the values are written ` &&
                                `again (CL_SU2X_API, replace mode, recorded in P_TRKORR); objects that are only in SU24 stay. ` &&
                                `Roles take the new values with their next merge (step Basis or PFCG). Reversible: SU24.`
      WHEN 'ROLE_UPDATE'   THEN `Creates the PFCG role P_ROLE (comment line marks it as created by this report) or ` &&
                                `extends an existing role (also one of other origin, except SAP roles): technical ` &&
                                `catalog(s) into the menu (as SAP does with its SAP_*_TCR_T roles), authorizations ` &&
                                `from the SU24 default values merged with the existing ones (values maintained in ` &&
                                `PFCG stay), no * added - fields without a default value stay open (ROLE_OPEN); an ` &&
                                `open field that has an SU24 value now (SU24_UPDATE) is filled by the next merge; profile ` &&
                                `generated - PFCG APIs (PRGN_*, CL_PFCG_MENU_MODIFY). Recorded in the customizing ` &&
                                `request P_RLTRK if given (roles have no package). Long-term: users of the role can ` &&
                                `start the apps. Reversible: uninstall step Basis (or PFCG).`
      WHEN 'ROLE_OPEN'     THEN `Hint only: the role has fields without a value (SU24 has no default value, e.g. ` &&
                                `which processes a monitoring app shows). Nothing is filled with * - maintain them ` &&
                                `in PFCG; until then the role grants nothing for that field.`
      WHEN 'ROLE_MISSING'  THEN `Hint only: the role does not exist and "create if missing" is off - create it in PFCG ` &&
                                `or switch the option on.`
      WHEN 'ROLE_WAITING'  THEN `Hint only: the technical catalog does not exist yet; the role takes it when it ` &&
                                `exists (step Developer, then run again).`
      WHEN 'ROLE_FOREIGN'  THEN `Hint only: P_ROLE is an SAP role (SAP_*, SAP namespace). It is never changed - copy ` &&
                                `it to the customer namespace and enter the copy as P_ROLE.`
      WHEN 'BCAT_UPDATE'   THEN `Creates the business catalog P_BCAT if missing and adds a reference to every tile ` &&
                                `and target mapping of the technical catalog(s); references to apps that no longer ` &&
                                `exist are removed, other entries stay. SAP's page builder API ` &&
                                `/UI2/CL_PB_API_CATALOG_PUB (customizing layer). LOCAL: only this client, no package, ` &&
                                `no request - repeat in every client and system (or Launchpad Content Manager ` &&
                                `/UI2/FLPCM_CUST). Roles with P_BCAT show the apps. Reversible: uninstall step Basis.`
      WHEN 'BCAT_MISSING'  THEN `Hint only: the business catalog does not exist and "create if missing" is off.`
      WHEN 'BCAT_FOREIGN'  THEN `Hint only: P_BCAT exists as cross-client business catalog (configuration layer). The ` &&
                                `page builder API records such a change only with a dialog, so it is not changed: ` &&
                                `maintain it in /UI2/FLPCM_CONF.`
      WHEN 'USER_ASSIGN'   THEN `Assigns P_ROLE to P_USER (added, valid from today, other roles stay; ` &&
                                `PRGN_RFC_ADD_USERS), user comparison for the role (RHAUTUPD_NEW, like PFUD) and ` &&
                                `clears the launchpad cache of the user. Changes the authorizations of that user, ` &&
                                `only in this client. Reversible: uninstall step My user (or SU01/PFCG).`
      WHEN 'USER_WAITING'  THEN `Hint only: the role does not exist yet - run step Basis first.`
      WHEN 'UNINST_USER'   THEN `Removes the assignment of P_ROLE to P_USER (PRGN_USER_ASSIGNMENT_CHANGE), user ` &&
                                `comparison, launchpad cache. Reversible: step My user.`
      WHEN 'UNINST_ROLE'   THEN `Deletes the role P_ROLE incl. its user assignments and profile ` &&
                                `(PRGN_ACTIVITY_GROUP_DELETE), recorded in P_RLTRK if given - only a role this report ` &&
                                `created. Reversible: step Basis creates it again.`
      WHEN 'UNINST_MENU'   THEN `Role of other origin: removes the node(s) of the technical catalog(s) from the menu ` &&
                                `of P_ROLE (CL_PFCG_MENU_MODIFY), merges the authorizations again and generates the ` &&
                                `profile; the role and its assignments stay. Recorded in P_RLTRK if given. ` &&
                                `Reversible: step Basis.`
      WHEN 'UNINST_BCAT'   THEN `Removes from P_BCAT the references to the apps of the content (without apps: all ` &&
                                `references to the technical catalog) and broken references. Page builder API, LOCAL ` &&
                                `in this client, not transported. Reversible: step Basis.`
      WHEN 'UNINST_APP'    THEN `Deletes the launchpad app (launchpad API), recorded in P_TRKORR. Business catalogs ` &&
                                `that reference it show nothing until it is deployed again (same IDs).`
      WHEN 'UNINST_SU24'   THEN `Deletes the SU24 values of the application (SU24 API), recorded in P_TRKORR.`
      WHEN 'UNINST_CAT'    THEN `Deletes the technical catalog (launchpad API), recorded in P_TRKORR.`
      WHEN 'NO_AUTH'       THEN `Hint only: you lack authorizations that SAP's APIs of this step check - the step is ` &&
                                `skipped. Ask the role administration or let it run the step.`
      WHEN 'CONTENT_ERROR' THEN `Hint only: the input is incomplete or inconsistent - nothing of it is created.`
      ELSE `` ).
  ENDMETHOD.


  METHOD fail.
    " an action failed: EXECUTE( ) sets FAILED of the row from MV_FAILED, never from the result text
    " (a name may contain "error"); the text keeps its ERROR prefix for the reader
    mv_failed = abap_true.
    r = i_text.
  ENDMETHOD.


  METHOD display.
    TYPES: BEGIN OF ty_out,
             category TYPE c LENGTH 14,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             info     TYPE c LENGTH 255,
             action   TYPE c LENGTH 40,
             result   TYPE c LENGTH 255,
             explain  TYPE string,
           END OF ty_out.
    DATA lt_out TYPE STANDARD TABLE OF ty_out WITH EMPTY KEY.
    lt_out = VALUE #( FOR ls_row IN mt_rows ( category = ls_row-category object = ls_row-object
                                              obj_name = ls_row-obj_name info = ls_row-info
                                              action = ls_row-action result = ls_row-result
                                              explain = explain( ls_row-category ) ) ).
    IF lt_out IS INITIAL.
      APPEND VALUE #( category = 'OK' info = `Nothing to do: the content exists` ) TO lt_out.
    ENDIF.
    TRY.
        cl_salv_table=>factory( IMPORTING r_salv_table = DATA(lo_salv) CHANGING t_table = lt_out ).
        lo_salv->get_columns( )->set_optimize( abap_true ).
        lo_salv->get_functions( )->set_all( abap_true ).
        lo_salv->display( ).
      CATCH cx_salv_msg INTO DATA(lx_salv).
        MESSAGE lx_salv TYPE 'I'.
    ENDTRY.
  ENDMETHOD.

ENDCLASS.


INITIALIZATION.
  t_stp    = `Steps`.
  c_sdev   = `1 Developer: catalog, launchpad app, SU24 values`.
  c_sbas   = `2 Basis: role and business catalog`.
  c_susr   = `3 My user: assign the role`.
  t_obj    = `Object (all steps)`.
  c_srvb   = `Service binding (OData V4)`.
  c_jobc   = `Application job catalog`.
  c_cat    = `Technical catalog`.
  t_dev    = `Step 1 - Developer`.
  c_newcat = `Create technical catalog if missing`.
  c_cattl  = `Catalog title (if new)`.
  c_semobj = `Semantic object`.
  c_action = `Action`.
  c_ui5id  = `UI5 app ID`.
  c_bsp    = `BSP application`.
  c_title  = `Tile title`.
  c_subtl  = `Tile subtitle`.
  c_start  = `SU24 default values: S_START (start authorization)`.
  c_facnac = `Package (Standard ABAP)`.
  c_trkorr = `Workbench request`.
  t_bas    = `Step 2 - Basis (role administration)`.
  c_role   = `Role (no package)`.
  c_newrol = `Create role if missing`.
  c_rolds  = `Role description (if new)`.
  c_rltrk  = `Customizing request (role)`.
  c_bcat   = `Business catalog (local)`.
  c_newbct = `Create business catalog if missing`.
  t_usr    = `Step 3 - My user`.
  c_user   = `User`.
  t_run    = `Execution`.
  c_uninst = `Uninstall the chosen steps instead`.
  c_test   = `Test run only`.

AT SELECTION-SCREEN OUTPUT.
  " a step without the authorizations of SAP's APIs: visible, but locked, with what is missing
  DATA(gv_ndev) = lcl_deployer=>missing_auth( lcl_deployer=>c_dev ).
  DATA(gv_nbas) = lcl_deployer=>missing_auth( lcl_deployer=>c_bas ).
  DATA(gv_nusr) = lcl_deployer=>missing_auth( lcl_deployer=>c_usr ).
  c_ndev = COND #( WHEN gv_ndev IS NOT INITIAL THEN |No authorization: { gv_ndev }| ).
  c_nbas = COND #( WHEN gv_nbas IS NOT INITIAL THEN |No authorization: { gv_nbas }| ).
  c_nusr = COND #( WHEN gv_nusr IS NOT INITIAL THEN |No authorization: { gv_nusr }| ).
  IF gv_ndev IS NOT INITIAL. CLEAR p_sdev. ENDIF.
  IF gv_nbas IS NOT INITIAL. CLEAR p_sbas. ENDIF.
  IF gv_nusr IS NOT INITIAL. CLEAR p_susr. ENDIF.
  LOOP AT SCREEN.
    CASE screen-group1.
      WHEN 'DEV'. screen-input  = COND #( WHEN gv_ndev IS INITIAL THEN 1 ELSE 0 ).
      WHEN 'BAS'. screen-input  = COND #( WHEN gv_nbas IS INITIAL THEN 1 ELSE 0 ).
      WHEN 'USR'. screen-input  = COND #( WHEN gv_nusr IS INITIAL THEN 1 ELSE 0 ).
      WHEN 'ND1'. screen-active = COND #( WHEN gv_ndev IS INITIAL THEN 0 ELSE 1 ).
      WHEN 'ND2'. screen-active = COND #( WHEN gv_nbas IS INITIAL THEN 0 ELSE 1 ).
      WHEN 'ND3'. screen-active = COND #( WHEN gv_nusr IS INITIAL THEN 0 ELSE 1 ).
    ENDCASE.
    MODIFY SCREEN.
  ENDLOOP.

AT SELECTION-SCREEN.
  " required fields of the chosen steps - only when the report is executed from its screen
  CHECK p_json IS INITIAL AND ( sscrfields-ucomm = 'ONLI' OR sscrfields-ucomm = 'SJOB' OR sscrfields-ucomm = 'PRIN' ).
  IF p_sdev = abap_false AND p_sbas = abap_false AND p_susr = abap_false.
    MESSAGE `Choose at least one step` TYPE 'E'.
  ENDIF.
  IF p_sdev = abap_true.
    IF p_srvb IS INITIAL AND p_jobc IS INITIAL AND p_cat IS INITIAL.
      MESSAGE `Developer: enter a service binding, an application job catalog or a technical catalog` TYPE 'E'.
    ENDIF.
    IF p_semobj IS NOT INITIAL AND ( p_srvb IS INITIAL OR p_cat IS INITIAL OR p_action IS INITIAL
                                     OR p_ui5id IS INITIAL OR p_bsp IS INITIAL OR p_title IS INITIAL ).
      MESSAGE `Developer: a launchpad app needs service binding, technical catalog, semantic object, action, ` &&
              `UI5 app ID, BSP application and tile title` TYPE 'E'.
    ENDIF.
    IF ( p_cat IS NOT INITIAL OR p_semobj IS NOT INITIAL ) AND p_facnac IS INITIAL AND p_uninst = abap_false.
      MESSAGE `Developer: enter the package for the launchpad content (Standard ABAP)` TYPE 'E'.
    ENDIF.
    IF p_facnac IS NOT INITIAL AND p_trkorr IS INITIAL.
      SELECT SINGLE korrflag FROM tdevc WHERE devclass = @p_facnac INTO @DATA(gv_korrflag).
      IF gv_korrflag IS NOT INITIAL.
        MESSAGE |Developer: package { p_facnac } records changes - enter a workbench request| TYPE 'E'.
      ENDIF.
    ENDIF.
  ENDIF.
  IF p_sbas = abap_true.
    IF p_cat IS INITIAL.
      MESSAGE `Basis: enter the technical catalog` TYPE 'E'.
    ENDIF.
    IF p_role IS INITIAL AND p_bcat IS INITIAL.
      MESSAGE `Basis: enter a role or a business catalog` TYPE 'E'.
    ENDIF.
  ENDIF.
  IF p_susr = abap_true AND ( p_role IS INITIAL OR p_user IS INITIAL ).
    MESSAGE `My user: enter role and user` TYPE 'E'.
  ENDIF.

START-OF-SELECTION.
  NEW lcl_deployer( )->run( ).