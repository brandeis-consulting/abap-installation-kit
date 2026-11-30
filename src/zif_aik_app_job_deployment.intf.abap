"! <p class="shorttext synchronized">Deployment descriptor of an application job (BAdI)</p>
"! Interface of the BAdI ZAIK_APP_JOB_DEPLOYMENT, filter JOB_CATALOG = name of the application job
"! catalog. One implementation per job catalog, next to it. Common types: ZIF_AIK_DEPLOYMENT_DESCRIPTOR.
INTERFACE zif_aik_app_job_deployment
  PUBLIC.

  INTERFACES if_badi_interface.
  INTERFACES zif_aik_deployment_descriptor.

  TYPES:
    BEGIN OF ty_descriptor,
      "! SU24 values of the application job catalog (object SAJC)
      su24 TYPE zif_aik_deployment_descriptor=>ty_su24,
    END OF ty_descriptor.

  "! SU24 values of the application job catalog in the filter
  METHODS get_descriptor RETURNING VALUE(result) TYPE ty_descriptor.

ENDINTERFACE.
