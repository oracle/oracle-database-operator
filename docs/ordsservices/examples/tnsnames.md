# OrdsSrvs Example: custom tnsnames.ora

This example demonstrates how to provide an external tnsnames.ora to the OrdsSrvs controller via a Kubernetes Secret.

## Create a tnsnames.ora Secret
Prepare a folder named "resources" containing a tnsnames.ora file, then create a Kubernetes Secret from it.

```bash
mkdir -p resources
cat > resources/tnsnames.ora <<EOF
TESTCASE =
  (DESCRIPTION =
    (ADDRESS = (PROTOCOL = TCP)(HOST = <cluster-ip>)(PORT = <port>))
    (CONNECT_DATA =
      (SERVICE_NAME = <service-name>)
    )
  )
EOF

kubectl create secret -n <namespace> generic myresources-tns-admin --from-file=./resources/tnsnames.ora
```

Replace \<cluster-ip\>, \<port\>, \<service-name\>, and \<namespace\> with your values.


## Providing a `tnsnames.ora`

These examples show how to configure an external `tnsnames.ora` using a Kubernetes
Secret. You can also use the external file with a ZIP wallet that lacks
`tnsnames.ora`.

### External `tnsnames.ora`

Add this entry under `spec.poolSettings` to reference the Secret created above.

```yaml
- poolName: example-pool
  db.connectionType: tns
  db.tnsAliasName: TESTCASE
  tnsAdminSecret:
    secretName: myresources-tns-admin
  db.username: ORDS_PUBLIC_USER
  db.secret:
    secretName: ords-auth
    passwordKey: dbAuth
```

Store the password for `ORDS_PUBLIC_USER` under the `dbAuth` key in the
`ords-auth` Secret in the OrdsSrvs namespace.

### External `tnsnames.ora` and a ZIP wallet

Add this entry under `spec.poolSettings` to use a Secure External Password Store
(SEPS) ZIP wallet with a separate `tnsnames.ora` file.

```yaml
- poolName: sales
  db.connectionType: tns
  db.tnsAliasName: SALESDB
  db.wallet.zip.service: SALESDB
  dbWalletSecret:
    secretName: seps-wallet
    walletName: sales-wallet.zip
  tnsAdminSecret:
    secretName: database-tns
```

Create both Secrets in the OrdsSrvs namespace. Store `sales-wallet.zip` in
`seps-wallet` and `tnsnames.ora` in `database-tns`. Use `SALESDB` as the alias in
`tnsnames.ora` and as the connect string for the credential stored in the wallet.

## Notes

- In both examples, `db.tnsAliasName` must match an alias in the `tnsnames.ora` supplied by `tnsAdminSecret`.
- Create the Secret in the same namespace as the OrdsSrvs resource.
- Handle Kubernetes Secrets and wallet files in accordance with your organization’s security and compliance policies.
