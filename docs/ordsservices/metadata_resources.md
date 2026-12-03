# OrdsSrvs Controller: Additional Labels, Annotations, and Resource Settings

This page describes how to configure labels, annotations, and container resources for `OrdsSrvs`.

These options are useful when you want to:

* Integrate with cluster tooling that relies on labels or annotations, such as log collectors, service discovery, or custom probes
* Add ownership or environment metadata for cost management and operational tracking
* Influence dynamic worker node allocation by defining CPU and memory requests and limits that the Kubernetes scheduler can use

## Prerequisites

See [OrdsSrvs prerequisites](./README.md#prerequisites).

## Example Manifest

This manifest is for demonstration only. Adapt it to your deployment.

Save the following manifest as `ordssrvs-metadata.yaml`:

```yaml
apiVersion: database.oracle.com/v4
kind: OrdsSrvs
metadata:
  name: ordssrvs-base
  namespace: NAMESPACE
spec:
  image: container-registry.oracle.com/database/ords:<ords-version>

  globalSettings:
    standalone.http.port: 8080

  poolSettings:
    - poolName: default
      db.connectionType: customurl
      db.customURL: jdbc:oracle:thin:@//CONNECTSTRING
      db.username: ORDS_PUBLIC_USER
      db.secret:
        secretName: <secret-name>
        passwordKey: dbAuth

  jdkJavaOptions: "-Xms384M -Xmx640M"
  resources:
    requests:
      cpu: "1"
      memory: "512Mi"
    limits:
      cpu: "2"
      memory: "1Gi"


  commonMetadata:
    additionalLabels:
      environment: dev
      app: reserved-will-be-ignored
    additionalAnnotations:
      contact: "platform-team"

  workload:
    metadata:
      additionalLabels:
        workload-tier: backend
        app.kubernetes.io/name: reserved-will-be-ignored
      additionalAnnotations:
        example.com/change-reason: "config-update-2026-03-23"

  podTemplate:
    metadata:
      additionalLabels:
        logging: enabled
      additionalAnnotations:
        example.com/diagnostics-port: "8080"

  service:
    metadata:
      additionalLabels:
        exposure: internal
      additionalAnnotations:
        example.com/dns-name: "app.internal.example.com"
```

Replace `<secret-name>` with an existing Secret in the resource namespace
containing the ORDS runtime user password under `dbAuth`.

Apply it:

```bash
kubectl apply -f ordssrvs-metadata.yaml
```

## How Metadata Is Applied

The controller builds labels and annotations in a predictable order.

### Labels

1. System labels
2. `spec.commonMetadata.additionalLabels`
3. Resource-specific additional labels

Resource-specific means:

* `spec.workload.metadata.additionalLabels` for the workload
* `spec.podTemplate.metadata.additionalLabels` for pods
* `spec.service.metadata.additionalLabels` for the Service

If the same non-system label key appears more than once, the later value overrides the earlier one.

### Annotations

1. System annotations
2. `spec.commonMetadata.additionalAnnotations`
3. Resource-specific additional annotations

Resource-specific means:

* `spec.workload.metadata.additionalAnnotations`
* `spec.podTemplate.metadata.additionalAnnotations`
* `spec.service.metadata.additionalAnnotations`

If the same annotation key appears more than once, the later value overrides the earlier one.

## Reserved Label Keys

The controller reserves a small set of label keys for its own operation. If you try to set them in additional labels, the values are treated as reserved and ignored.

Reserved label keys:

* `app`
* `app.kubernetes.io/name`
* `app.kubernetes.io/instance`
* `app.kubernetes.io/managed-by`
* `app.kubernetes.io/component`
* `oracle.com/ords-operator-filter`

In the example above, these custom labels are reserved and ignored:

* `spec.commonMetadata.additionalLabels.app`
* `spec.workload.metadata.additionalLabels.app.kubernetes.io/name`

This ensures the operator keeps control of selector and system identity labels.

## Resource Requirements

The `spec.resources` section uses the standard Kubernetes `ResourceRequirements` structure.

Tune the container memory limit and the Java heap together. The CPU, memory, and heap values on this page are for demonstration only.

```yaml
spec:
  jdkJavaOptions: "-Xms384M -Xmx640M"
  resources:
    requests:
      cpu: "1"
      memory: "512Mi"
    limits:
      cpu: "2"
      memory: "1Gi"
```

The operator passes `spec.jdkJavaOptions` to the JVM through the `JDK_JAVA_OPTIONS` environment variable. The Java heap holds objects allocated by ORDS and its libraries. In this example:

* `-Xms384M` sets the initial heap size to `384Mi` when the JVM starts.
* `-Xmx640M` allows the heap to grow to `640Mi` as the workload increases. With a `1Gi` container limit, this leaves `384Mi` for thread stacks, direct buffers, and other memory outside the heap.

If you want the maximum heap to scale with the container memory limit, you can use `-XX:MaxRAMPercentage` in place of `-Xmx`. For example, `-XX:MaxRAMPercentage=60.0` targets a maximum heap of about `614Mi` when the JVM detects a `1Gi` limit. You can still set the initial heap independently with `-Xms`.

These resource settings are applied to both:

* the ORDS init container
* the main ORDS container

This is useful when you want to:

* Reserve enough CPU and memory for ORDS startup and runtime
* Influence placement on worker nodes through Kubernetes scheduling
* Support cost management and capacity planning in shared clusters

Kubernetes uses the resource requests to schedule the pod. If no eligible node can satisfy the requests, the pod may remain pending.

## What This Example Produces

From the example manifest:

* All generated resources receive the common annotation:
  * `contact: platform-team`
* The workload receives:
  * label `workload-tier: backend`
  * annotation `example.com/change-reason: config-update-2026-03-23`
* The pod template receives:
  * label `logging: enabled`
  * annotation `example.com/diagnostics-port: 8080`
* The Service receives:
  * label `exposure: internal`
  * annotation `example.com/dns-name: app.internal.example.com`
* The reserved label keys are ignored:
  * `app`
  * `app.kubernetes.io/name`

## Notes

* Use `spec.commonMetadata` for metadata that should be shared across generated resources.
* Use `spec.workload.metadata`, `spec.podTemplate.metadata`, and `spec.service.metadata` when you need different metadata on each resource type.
* Labels reserved by the operator are treated as reserved and ignored even if specified by the user.
* Annotations are not filtered in the same way as labels.
* `spec.resources` uses standard Kubernetes resource syntax and applies to both init and main ORDS containers.
