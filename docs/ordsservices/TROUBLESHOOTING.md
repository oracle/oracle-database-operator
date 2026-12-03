
# Troubleshooting

### OrdsSrvs container names

OrdsSrvs pods use stable container names:

| Container | Name |
| --- | --- |
| Init container | `ordssrvs-init` |
| Main ORDS container | `ordssrvs-main` |
| HTTP access log forwarder sidecar | `ordssrvs-access-log-forwarder` |

Use these names with `kubectl logs`, `kubectl exec`, and `kubectl cp`.

### Startup duration

Image downloads and ORDS initialization can take several minutes. Database
schema installation or upgrade can extend initialization when
`autoUpgradeORDS` or `autoUpgradeAPEX` is enabled. Watch the resource status and
inspect the `ordssrvs-init` logs to distinguish progress from an error.

### HTTP 400 from ORDS probes

If ORDS is running but a probe returns HTTP 400, verify the `Host` header. When
`standalone.https.host` is configured, the HTTP `Host` header must use that
hostname instead of `localhost`:

```bash
curl -k -i -H "Host: <standalone.https.host>" https://<pod-ip>:8443/favicon.ico
```

When using Central Configuration, keep `standalone.https.host`,
`standalone.https.port`, and `standalone.http.port` consistent between the
server configuration and the `OrdsSrvs` custom resource. The controller uses
the values in the custom resource to configure container probes.

### Init container error

Check the pod status and verify the init outcome

----
*Command:*
```bash
kubectl get pods -n <namespace>
```

*Example:*
```bash
kubectl get pods -n ordsnamespace
```

Example output:

```text
NAME                               READY   STATUS                  RESTARTS      AGE
ords-multi-pool-55db776994-7rrff   0/1     Init:CrashLoopBackOff   6 (61s ago)   12m
```
In case of error identify the *initContainer* name

----
*Command:*
```bash
kubectl get pod -n <namespace> -o="custom-columns=NAME:.metadata.name,INIT-CONTAINERS:.spec.initContainers[*].name,CONTAINERS:.spec.containers[*].name"
```

Use the initContainers info to dump log information
**Command:**
```bash
kubectl logs -f --since=0 <podname> -n <namespace> -c ordssrvs-init
```

*Example:*

In this particular case we are providing wrong credential: "SYT" user does not exist

```text
kubectl logs -f --since=0 ords-multi-pool-55db776994-m7782 -n ordsnamespace -c ordssrvs-init

[..omissis...]
Running SQL...
Picked up JAVA_TOOL_OPTIONS: -Doracle.ml.version_check=false
BACKTRACE [24:09:17 08:59:03]

filename:line   function
-------------   --------
/opt/oracle/sa/bin/init_script.sh:115   run_sql
/opt/oracle/sa/bin/init_script.sh:143   check_adb
/opt/oracle/sa/bin/init_script.sh:401   main
SQLERROR:
  USER          = SYT
  URL           = jdbc:oracle:thin:@PDB2
  Error Message = 🔥ORA-01017: invalid username/password;🔥 logon denied
Pool: pdb2, Exit Code: 1
Pool: pdb1, Exit Code: 1
```

---
*Diag shell* Use the following script to dump the container init log

```bash
#!/bin/bash
NAMESPACE=${1:-"ordsnamespace"}
KUBECTL=/usr/bin/kubectl
for _pod in `${KUBECTL} get pods  --no-headers -o custom-columns=":metadata.name" --no-headers -n ${NAMESPACE}`
do
        for _podinit in   `${KUBECTL} get pod ${_pod} -n ${NAMESPACE} -o="custom-columns=INIT-CONTAINERS:.spec.initContainers[*].name" --no-headers`
        do
        echo "DUMPINIT ${_pod}:${_podinit}"
        ${KUBECTL} logs -f --since=0 ${_pod} -n ${NAMESPACE} -c ${_podinit}
        done
done
```

## ORDS initialization and pool errors

Get pod name

*Command:*
```bash
kubectl get pods -n <namespace>
```

*Example:*
```bash
kubectl get pods -n ordsnamespace
```

Example output:

```text
NAME                               READY   STATUS    RESTARTS   AGE
ords-multi-pool-55db776994-m7782   1/1     Running   0          2m51s
```
----
Dump the init container log:

*Commands:*
```bash
kubectl logs --since=0 <podname> -c ordssrvs-init -n <namespace>
```

### ZIP wallet initialization

OrdsSrvs extracts a ZIP wallet during init in two cases.

- **SQLcl connection check with an external `tnsnames.ora`.** ORDS supports a
  ZIP wallet and a separate `tnsnames.ora`, but SQLcl cannot use that layout
  directly. When the ZIP lacks `tnsnames.ora`, init extracts the wallet into
  `unzipped_wallet/` and copies `tnsnames.ora` there from `tnsAdminSecret`.
- **ORDS install/upgrade for a `zipWallet` pool.** When the ZIP contains
  `tnsnames.ora` at its root, SQLcl uses the ZIP directly through `CLOUDCONFIG`.
  If the install/upgrade admin task runs, init extracts the ZIP so the installer
  can resolve the TNS alias. The admin password comes from `db.adminUser.secret`.
  Init skips this task for pools whose runtime credentials come only from a SEPS wallet.

The `unzipped_wallet/` volume is mounted only in the init container. At runtime,
ORDS uses the original ZIP wallet and any external TNS files from their
configured locations.

If SQLcl cannot resolve the alias, use the ZIP entry list in the `ordssrvs-init`
log to identify which `tnsnames.ora` to check. If the file is supplied separately,
verify that `tnsAdminSecret` contains it and that it defines the pool's TNS alias.

### Runtime pool errors

For pool connection failures after startup, inspect the main ORDS container:

```text
kubectl logs --since=0 ords-multi-pool-55db776994-m7782 -c ordssrvs-main -n ordsnamespace
[..omissis..]
2024-09-17T09:47:39.227Z WARNING     The pool named: |pdb2|lo| is invalid and will be ignored: ORDS was unable to make a connection to the database. The database user specified by db.username configuration setting is locked. The connection pool named: |pdb2|lo| had the following error(s): 🔥ORA-28000: The account is locked.🔥

2024-09-17T09:47:39.370Z WARNING     The pool named: |pdb1|lo| is invalid and will be ignored: ORDS was unable to make a connection to the database. The database user specified by db.username configuration setting is locked. The connection pool named: |pdb1|lo| had the following error(s): 🔥ORA-28000: The account is locked.🔥

2024-09-17T09:47:39.375Z INFO

Mapped local pools from /opt/oracle/sa/config/databases:
  /ords/pdb1/                         => pdb1                           => INVALID
  /ords/pdb2/                         => pdb2                           => INVALID


2024-09-17T09:47:39.420Z INFO        Oracle REST Data Services initialized
Oracle REST Data Services version : 24.1.1.r1201228
Oracle REST Data Services server info: jetty/10.0.20
Oracle REST Data Services java info: Java HotSpot(TM) 64-Bit Server VM 11.0.15+8-LTS-149
```

*Solution:* Connect to the container db to unlock the account

```sql
alter user ORDS_PUBLIC_USER account unlock;
```
