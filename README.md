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
| [`src/`](src/) | The deployment descriptor contract (package `ZAIK`): enhancement spot `ZAIK_DEPLOYMENT_DESCRIPTORS` with one BAdI per object type. The installer installs it itself before the first project repository. |

## Contract 1: installation descriptor

A file `installer/installation-descriptor.json` in the project's entry repository (branch `main`): root package,
template packages, package structure with the ABAP language version of every package, repositories in installation
order (required or optional), launchpad catalogs, object name patterns. Example:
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
