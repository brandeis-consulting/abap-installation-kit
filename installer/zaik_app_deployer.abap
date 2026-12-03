REPORT zaik_app_deployer.
*&---------------------------------------------------------------------*
*& ABAP Installation Kit - app deployer
*& https://github.com/brandeis-consulting/abap-installation-kit
*&
*& Creates what abapGit cannot deliver for an app or an application job
*& catalog: technical launchpad catalog (UIAC), launchpad app (UIAD:
*& target mapping and tile) and SU24 default values - with SAP's own
*& APIs, every change recorded in the request P_TRKORR. Uninstall
*& (P_UNINST) deletes them again. Like the installer it is a tool for
*& the development system: copy it into $TMP, nothing depends on it.
*&
*& Two ways to use it:
*& - Dialog, without Git: service binding or job catalog and the values
*&   of the launchpad app on the screen; SU24 with S_START only.
*& - Called by ZAIK_INSTALL_AND_REPAIR: the installer reads the values
*&   from the installation descriptor of the project (keys apps and
*&   jobCatalogs) and passes them as JSON (P_JSON, SUBMIT only), then
*&   reads the findings from memory ID ZAIK_APP_DEPLOYER.
*&
*& Every run checks first: a test run (P_TEST) only lists what is
*& missing and what would be done. Existing content is never
*& overwritten.
*&
*& Findings (category - what happens):
*&  LP_CATALOG    technical catalog missing: created (CL_SUI_TM_CAT_WRITER)
*&                in P_FACNAC, recorded in P_TRKORR
*&  LP_BROKEN_REF hint: business catalogs reference apps of the catalog
*&                that no longer exist
*&  LP_APP        launchpad app missing: created (CL_SUI_TM_APP_WRITER) in
*&                P_FACNAC with stable IDs (MD5 of catalog, semantic
*&                object, action), recorded in P_TRKORR; UI5 app index
*&                of the BSP recalculated afterwards
*&  SU24_WAITING  hint: the application has no USOBHASH yet (activate the
*&                service binding first)
*&  SU24_MISSING  no SU24 values yet: written (CL_SU2X_API), recorded in
*&                P_TRKORR; existing values are never changed
*&  UNINST_APP    uninstall: launchpad app deleted (launchpad API)
*&  UNINST_SU24   uninstall: SU24 values deleted (SU24 API)
*&  UNINST_CAT    uninstall: technical catalog deleted (launchpad API)
*&  CONTENT_ERROR the input is incomplete (e.g. an app in a catalog that
*&                is neither given nor in the system)
*&---------------------------------------------------------------------*

SELECTION-SCREEN BEGIN OF BLOCK obj WITH FRAME TITLE t_obj.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_srvb FOR FIELD p_srvb.
    PARAMETERS p_srvb TYPE sobj_name.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_jobc FOR FIELD p_jobc.
    PARAMETERS p_jobc TYPE sobj_name.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK obj.

SELECTION-SCREEN BEGIN OF BLOCK lpa WITH FRAME TITLE t_lpa.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_cat FOR FIELD p_cat.
    PARAMETERS p_cat TYPE c LENGTH 60.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_cattl FOR FIELD p_cattl.
    PARAMETERS p_cattl TYPE c LENGTH 60 LOWER CASE.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_semobj FOR FIELD p_semobj.
    PARAMETERS p_semobj TYPE c LENGTH 30 LOWER CASE.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_action FOR FIELD p_action.
    PARAMETERS p_action TYPE c LENGTH 60 LOWER CASE.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_ui5id FOR FIELD p_ui5id.
    PARAMETERS p_ui5id TYPE c LENGTH 70 LOWER CASE.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_bsp FOR FIELD p_bsp.
    PARAMETERS p_bsp TYPE c LENGTH 30.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_title FOR FIELD p_title.
    PARAMETERS p_title TYPE c LENGTH 60 LOWER CASE.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_subtl FOR FIELD p_subtl.
    PARAMETERS p_subtl TYPE c LENGTH 60 LOWER CASE.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK lpa.

SELECTION-SCREEN BEGIN OF BLOCK aut WITH FRAME TITLE t_aut.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_start AS CHECKBOX DEFAULT 'X'.
    SELECTION-SCREEN COMMENT 3(60) c_start FOR FIELD p_start.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK aut.

SELECTION-SCREEN BEGIN OF BLOCK run WITH FRAME TITLE t_run.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_facnac FOR FIELD p_facnac.
    PARAMETERS p_facnac TYPE devclass.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    SELECTION-SCREEN COMMENT 1(31) c_trkorr FOR FIELD p_trkorr.
    PARAMETERS p_trkorr TYPE trkorr.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_uninst AS CHECKBOX.
    SELECTION-SCREEN COMMENT 3(60) c_uninst FOR FIELD p_uninst.
  SELECTION-SCREEN END OF LINE.
  SELECTION-SCREEN BEGIN OF LINE.
    PARAMETERS p_test AS CHECKBOX DEFAULT 'X'.
    SELECTION-SCREEN COMMENT 3(60) c_test FOR FIELD p_test.
  SELECTION-SCREEN END OF LINE.
SELECTION-SCREEN END OF BLOCK run.

" SUBMIT only (installer): content as JSON instead of the screen values -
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
           " one finding; the same structure is read by the installer (memory ID ZAIK_APP_DEPLOYER)
           BEGIN OF ty_row,
             category TYPE c LENGTH 14,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             info     TYPE string,
             action   TYPE string,      " empty = hint only
             follow   TYPE abap_bool,   " follow-up (not a step of the installation)
             result   TYPE string,
           END OF ty_row,
           tt_row TYPE STANDARD TABLE OF ty_row WITH EMPTY KEY.

    CONSTANTS c_memory_id TYPE c LENGTH 17 VALUE 'ZAIK_APP_DEPLOYER'.

    METHODS run.

  PRIVATE SECTION.
    DATA ms_content TYPE ty_content.
    DATA mt_rows    TYPE tt_row.
    DATA mv_error   TYPE string.

    METHODS read_input.
    METHODS detect.
    METHODS detect_uninstall.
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
    METHODS app_of IMPORTING i_name TYPE csequence RETURNING VALUE(rs) TYPE ty_app.
    METHODS catalog_references IMPORTING i_catalog TYPE csequence i_broken TYPE abap_bool
                               RETURNING VALUE(r) TYPE string.
    METHODS app_index IMPORTING i_bsp TYPE csequence RETURNING VALUE(r) TYPE string.
    METHODS stable_id IMPORTING i_key TYPE string RETURNING VALUE(r) TYPE string.
    METHODS exception_text IMPORTING ix TYPE REF TO cx_root RETURNING VALUE(r) TYPE string.
    METHODS rec IMPORTING i_object TYPE trobjtype i_name TYPE csequence i_default TYPE csequence OPTIONAL
                          i_test TYPE abap_bool DEFAULT abap_false RETURNING VALUE(r) TYPE string.
    METHODS tadir_exists IMPORTING i_object TYPE trobjtype i_name TYPE csequence RETURNING VALUE(r) TYPE abap_bool.
    METHODS display.
ENDCLASS.


CLASS lcl_deployer IMPLEMENTATION.

  METHOD run.
    read_input( ).
    IF mv_error IS NOT INITIAL.
      add( i_category = 'CONTENT_ERROR' i_object = 'PROG' i_name = sy-repid i_info = mv_error ).
    ELSEIF p_uninst = abap_true.
      detect_uninstall( ).
    ELSE.
      detect( ).
    ENDIF.
    " execute: every finding with an action, or only P_ITEM; a test run says what it would do
    LOOP AT mt_rows ASSIGNING FIELD-SYMBOL(<ls_row>) WHERE action IS NOT INITIAL.
      IF p_item IS NOT INITIAL AND condense( p_item ) <> |{ <ls_row>-category } { <ls_row>-object } { <ls_row>-obj_name }|.
        CONTINUE.
      ENDIF.
      execute( EXPORTING i_test = p_test CHANGING cs_row = <ls_row> ).
    ENDLOOP.
    IF p_item IS NOT INITIAL.
      DELETE mt_rows WHERE action IS INITIAL OR result IS INITIAL.
    ENDIF.
    EXPORT rows = mt_rows TO MEMORY ID c_memory_id.
    IF p_nodisp = abap_false.
      display( ).
    ENDIF.
  ENDMETHOD.


  METHOD read_input.
    " JSON of the installer, else the screen (one service binding or job catalog)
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
    IF p_srvb IS INITIAL AND p_jobc IS INITIAL.
      mv_error = `Enter a service binding or an application job catalog`.
      RETURN.
    ENDIF.
    DATA(lv_langu) = CONV string( sy-langu ).
    IF p_srvb IS NOT INITIAL AND p_semobj IS NOT INITIAL.
      APPEND VALUE #( catalog         = to_upper( condense( p_cat ) )
                      semantic_object = condense( p_semobj )
                      action          = condense( p_action )
                      ui5_app_id      = condense( p_ui5id )
                      bsp             = to_upper( condense( p_bsp ) )
                      texts           = VALUE #( ( langu = lv_langu title = condense( p_title )
                                                   subtitle = condense( p_subtl ) ) ) ) TO ms_content-apps.
      APPEND VALUE #( id     = to_upper( condense( p_cat ) )
                      titles = VALUE #( ( langu = lv_langu
                                          title = COND #( WHEN p_cattl IS NOT INITIAL THEN condense( p_cattl )
                                                          ELSE to_upper( condense( p_cat ) ) ) ) ) )
             TO ms_content-catalogs.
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
    " what the content defines but the system lacks
    IF ( ms_content-catalogs IS NOT INITIAL OR ms_content-apps IS NOT INITIAL ) AND p_facnac IS INITIAL.
      add( i_category = 'CONTENT_ERROR' i_object = 'DEVC' i_name = `P_FACNAC`
           i_info = `Enter the package for launchpad content (Standard ABAP, not in a repository)` ).
      RETURN.
    ENDIF.
    LOOP AT ms_content-catalogs INTO DATA(ls_catalog).
      SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_catalog-id INTO @DATA(lv_catalog).
      IF sy-subrc <> 0.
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
        CONTINUE.   " BSP not installed (yet), e.g. an app of a repository that is not installed
      ENDIF.
      IF NOT line_exists( ms_content-catalogs[ id = ls_app-catalog ] ).
        SELECT SINGLE @abap_true FROM sui_tm_mm_cat WHERE id = @ls_app-catalog INTO @DATA(lv_cat_exists).
        IF sy-subrc <> 0.
          add( i_category = 'CONTENT_ERROR' i_object = 'UIAD' i_name = lv_name
               i_info = |Catalog { ls_app-catalog } of app { ls_app-ui5_app_id } is missing and has no title - not created| ).
          CONTINUE.
        ENDIF.
        CLEAR lv_cat_exists.
      ENDIF.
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
      ENDIF.
      CLEAR: lv_exists, ls_hash.
    ENDLOOP.
  ENDMETHOD.


  METHOD detect_uninstall.
    " what exists of the content: apps and SU24 values first, the catalogs last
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


  METHOD execute.
    cs_row-result = SWITCH #( cs_row-category
                      WHEN 'LP_CATALOG'   THEN create_catalog( i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'LP_APP'       THEN create_lp_app( i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'SU24_MISSING' THEN create_su24( i_object = cs_row-object i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'UNINST_APP'   THEN delete_app( i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'UNINST_SU24'  THEN delete_su24( i_object = cs_row-object i_name = cs_row-obj_name i_test = i_test )
                      WHEN 'UNINST_CAT'   THEN delete_catalog( i_name = cs_row-obj_name i_test = i_test ) ).
  ENDMETHOD.


  METHOD add.
    APPEND VALUE #( category = i_category object = i_object obj_name = i_name info = i_info
                    action = i_action follow = i_follow ) TO mt_rows.
  ENDMETHOD.


  METHOD create_catalog.
    READ TABLE ms_content-catalogs INTO DATA(ls_catalog) WITH KEY id = CONV string( i_name ).
    IF sy-subrc <> 0.
      r = `ERROR: catalog not in the input`.
      RETURN.
    ENDIF.
    IF p_facnac IS INITIAL.
      r = `ERROR: P_FACNAC (package for launchpad content, Standard ABAP) is empty`.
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
        r = |ERROR: { exception_text( lx_error ) }|.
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
      r = `ERROR: app not in the input`.
      RETURN.
    ENDIF.
    IF p_facnac IS INITIAL.
      r = `ERROR: P_FACNAC (package for launchpad content, Standard ABAP) is empty`.
      RETURN.
    ENDIF.
    " the catalog first
    SELECT SINGLE id FROM sui_tm_mm_cat WHERE id = @ls_app-catalog INTO @DATA(lv_catalog).
    IF sy-subrc <> 0 AND i_test = abap_false.
      DATA(lv_catalog_result) = create_catalog( i_name = ls_app-catalog i_test = abap_false ).
      IF lv_catalog_result CS 'ERROR'.
        r = |ERROR: catalog { ls_app-catalog }: { lv_catalog_result }|.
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
        " new installation, business catalogs that reference the app (tile, target mapping) work again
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
          r = `ERROR: written, but not found afterwards`.
          RETURN.
        ENDIF.
        r = |Created UIAD { lv_app_id } in { p_facnac }, | &&
            |{ rec( i_object = 'UIAD' i_name = lv_app_id i_default = p_facnac ) }{ app_index( ls_app-bsp ) }|.
      CATCH cx_root INTO DATA(lx_error).
        r = |ERROR: { exception_text( lx_error ) }|.
    ENDTRY.
  ENDMETHOD.


  METHOD create_su24.
    READ TABLE ms_content-su24 INTO DATA(ls_su24)
         WITH KEY object = CONV string( i_object ) name = CONV string( i_name ).
    IF sy-subrc <> 0.
      r = `ERROR: SU24 values not in the input`.
      RETURN.
    ENDIF.
    SELECT SINGLE * FROM usobhash
      WHERE pgmid = 'R3TR' AND object = @i_object AND obj_name = @i_name
      INTO @DATA(ls_hash).
    IF sy-subrc <> 0.
      r = `ERROR: no USOBHASH entry (activate the service binding first)`.
      RETURN.
    ENDIF.

    DATA lr_x TYPE REF TO cl_su2x_api=>tt_usobx_c.
    DATA lr_t TYPE REF TO cl_su2x_api=>tt_usobt_c.
    CREATE DATA lr_x.
    CREATE DATA lr_t.
    DATA(lv_values) = 0.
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
        " the merge mode returns 'wrong call' (64) also on success - the result is the log and
        " the database afterwards
        lo_api->su24_set_data_buf( it_appl      = lt_appl
                                   ir_t_usobx_c = lr_x
                                   ir_t_usobt_c = lr_t ).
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
        r = COND #( WHEN lv_written = abap_true
                      THEN |Written: { lines( lr_x->* ) } object(s), { lv_values } value(s), | &&
                           |{ rec( i_object = 'SUSH' i_name = lv_sush ) }|
                    ELSE |ERROR: SU24 API returned { lv_rc }:{ lv_messages }| ).
      CATCH cx_root INTO DATA(lx_error).
        r = |ERROR: { lx_error->get_text( ) }|.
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
        r = |ERROR: app { lv_app_id }: { exception_text( lx_app ) }|.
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
        r = COND #( WHEN lv_errors IS INITIAL THEN |Deleted, { lv_rec }| ELSE |ERROR:{ lv_errors }| ).
      CATCH cx_root INTO DATA(lx_su24).
        r = |ERROR: { exception_text( lx_su24 ) }|.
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
        r = |ERROR: catalog { lv_catalog }: { exception_text( lx_catalog ) }|.
    ENDTRY.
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
        r = |; ERROR app index: { exception_text( lx_idx ) }|.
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


  METHOD display.
    TYPES: BEGIN OF ty_out,
             category TYPE c LENGTH 14,
             object   TYPE trobjtype,
             obj_name TYPE sobj_name,
             info     TYPE c LENGTH 255,
             action   TYPE c LENGTH 40,
             result   TYPE c LENGTH 255,
           END OF ty_out.
    DATA lt_out TYPE STANDARD TABLE OF ty_out WITH EMPTY KEY.
    lt_out = VALUE #( FOR ls_row IN mt_rows ( category = ls_row-category object = ls_row-object
                                              obj_name = ls_row-obj_name info = ls_row-info
                                              action = ls_row-action result = ls_row-result ) ).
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
  t_obj    = `Object`.
  c_srvb   = `Service binding (OData V4)`.
  c_jobc   = `Application job catalog`.
  t_lpa    = `Launchpad app (service binding only)`.
  c_cat    = `Technical catalog`.
  c_cattl  = `Catalog title (if new)`.
  c_semobj = `Semantic object`.
  c_action = `Action`.
  c_ui5id  = `UI5 app ID`.
  c_bsp    = `BSP application`.
  c_title  = `Tile title`.
  c_subtl  = `Tile subtitle`.
  t_aut    = `Authorizations`.
  c_start  = `SU24 default values: S_START (start authorization)`.
  t_run    = `Execution`.
  c_facnac = `Package for launchpad content`.
  c_trkorr = `Record changes in request`.
  c_uninst = `Delete the content instead`.
  c_test   = `Test run only`.

START-OF-SELECTION.
  NEW lcl_deployer( )->run( ).
