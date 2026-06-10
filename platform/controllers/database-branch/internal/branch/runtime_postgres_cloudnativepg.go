package branch

import (
	"context"
	"fmt"

	batchv1 "k8s.io/api/batch/v1"
	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/apimachinery/pkg/types"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

const (
	DefaultImage = "ghcr.io/cloudnative-pg/postgresql:17"
)

var CloudNativePGClusterGVK = schema.GroupVersionKind{
	Group:   "postgresql.cnpg.io",
	Version: "v1",
	Kind:    "Cluster",
}

type PostgresCloudNativePGRuntime struct{}

func (PostgresCloudNativePGRuntime) ID() string {
	return RuntimePostgresCloudNativePG
}

func (PostgresCloudNativePGRuntime) Engine() string {
	return EnginePostgres
}

func (adapter PostgresCloudNativePGRuntime) ReconcileRuntime(ctx context.Context, c client.Client, spec BranchSpec, branch *unstructured.Unstructured) error {
	return reconcileUnstructured(ctx, c, adapter.BuildCluster(spec, branch))
}

func (adapter PostgresCloudNativePGRuntime) RuntimeReady(ctx context.Context, c client.Client, spec BranchSpec) (bool, error) {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(CloudNativePGClusterGVK)
	if err := c.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: adapter.RuntimeResourceName(spec)}, cluster); err != nil {
		return false, err
	}
	conditions, _, _ := unstructured.NestedSlice(cluster.Object, "status", "conditions")
	for _, item := range conditions {
		condition, ok := item.(map[string]any)
		if !ok {
			continue
		}
		if condition["type"] == "Ready" && condition["status"] == "True" {
			return true, nil
		}
	}
	return false, nil
}

func (PostgresCloudNativePGRuntime) RuntimeResourceName(spec BranchSpec) string {
	return boundedDNSLabel(fmt.Sprintf("%s-pg", spec.Name), 52)
}

func (adapter PostgresCloudNativePGRuntime) RWServiceName(spec BranchSpec) string {
	return fmt.Sprintf("%s-rw", adapter.RuntimeResourceName(spec))
}

func (adapter PostgresCloudNativePGRuntime) ConnectionSecretName(spec BranchSpec) string {
	return boundedDNSLabel(fmt.Sprintf("%s-%s", adapter.RuntimeResourceName(spec), spec.Owner), 63)
}

func (adapter PostgresCloudNativePGRuntime) BuildSchemaCopyJob(spec BranchSpec, sourceSecretName string, branch *unstructured.Unstructured) *batchv1.Job {
	name := SchemaCopyJobName(spec)
	labels := childLabels(spec, adapter)
	labels[SchemaCopyJobLabel] = name
	nonRoot := true
	user := int64(26)
	fsGroup := int64(26)
	allowPrivilegeEscalation := false
	readOnlyRootFilesystem := true
	backoffLimit := int32(0)
	ttlSeconds := int32(3600)

	return &batchv1.Job{
		ObjectMeta: metav1.ObjectMeta{
			Name:            name,
			Namespace:       spec.Namespace,
			Labels:          labels,
			OwnerReferences: ownerRefs(branch),
		},
		Spec: batchv1.JobSpec{
			BackoffLimit:            &backoffLimit,
			TTLSecondsAfterFinished: &ttlSeconds,
			Template: corev1.PodTemplateSpec{
				ObjectMeta: metav1.ObjectMeta{Labels: labels},
				Spec: corev1.PodSpec{
					RestartPolicy:                corev1.RestartPolicyNever,
					AutomountServiceAccountToken: ptr(false),
					SecurityContext: &corev1.PodSecurityContext{
						RunAsNonRoot: &nonRoot,
						RunAsUser:    &user,
						RunAsGroup:   &user,
						FSGroup:      &fsGroup,
						SeccompProfile: &corev1.SeccompProfile{
							Type: corev1.SeccompProfileTypeRuntimeDefault,
						},
					},
					Containers: []corev1.Container{
						{
							Name:            "schema-copy",
							Image:           DefaultImage,
							ImagePullPolicy: corev1.PullIfNotPresent,
							Command: []string{
								"/bin/sh",
								"-ec",
								`pg_dump --schema-only --no-owner --no-privileges "$SOURCE_DATABASE_URL" | psql "$TARGET_DATABASE_URL"`,
							},
							Env: []corev1.EnvVar{
								{
									Name: "SOURCE_DATABASE_URL",
									ValueFrom: &corev1.EnvVarSource{SecretKeyRef: &corev1.SecretKeySelector{
										LocalObjectReference: corev1.LocalObjectReference{Name: sourceSecretName},
										Key:                  "uri",
									}},
								},
								{
									Name: "TARGET_DATABASE_URL",
									ValueFrom: &corev1.EnvVarSource{SecretKeyRef: &corev1.SecretKeySelector{
										LocalObjectReference: corev1.LocalObjectReference{Name: adapter.ConnectionSecretName(spec)},
										Key:                  "uri",
									}},
								},
							},
							SecurityContext: &corev1.SecurityContext{
								AllowPrivilegeEscalation: &allowPrivilegeEscalation,
								ReadOnlyRootFilesystem:   &readOnlyRootFilesystem,
								Capabilities:             &corev1.Capabilities{Drop: []corev1.Capability{"ALL"}},
							},
							VolumeMounts: []corev1.VolumeMount{
								{Name: "tmp", MountPath: "/tmp"},
							},
						},
					},
					Volumes: []corev1.Volume{
						{Name: "tmp", VolumeSource: corev1.VolumeSource{EmptyDir: &corev1.EmptyDirVolumeSource{}}},
					},
				},
			},
		},
	}
}

func (adapter PostgresCloudNativePGRuntime) CleanupRefs(spec BranchSpec) []ObjectRef {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(CloudNativePGClusterGVK)
	refs := []ObjectRef{
		{
			Key:    types.NamespacedName{Namespace: spec.Namespace, Name: adapter.RuntimeResourceName(spec)},
			Object: cluster,
		},
	}
	for _, name := range []string{
		adapter.ConnectionSecretName(spec),
		fmt.Sprintf("%s-ca", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-replication", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-server", adapter.RuntimeResourceName(spec)),
	} {
		refs = append(refs, ObjectRef{
			Key:    types.NamespacedName{Namespace: spec.Namespace, Name: name},
			Object: &corev1.Secret{},
		})
	}
	for _, name := range []string{
		fmt.Sprintf("%s-r", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-ro", adapter.RuntimeResourceName(spec)),
		adapter.RWServiceName(spec),
	} {
		refs = append(refs, ObjectRef{
			Key:    types.NamespacedName{Namespace: spec.Namespace, Name: name},
			Object: &corev1.Service{},
		})
	}
	for _, name := range []string{fmt.Sprintf("%s-1", adapter.RuntimeResourceName(spec))} {
		refs = append(refs,
			ObjectRef{
				Key:    types.NamespacedName{Namespace: spec.Namespace, Name: name},
				Object: &corev1.PersistentVolumeClaim{},
			},
			ObjectRef{
				Key:    types.NamespacedName{Namespace: spec.Namespace, Name: name},
				Object: &corev1.Pod{},
			},
		)
	}
	return refs
}

func (adapter PostgresCloudNativePGRuntime) StatusFields(spec BranchSpec) map[string]any {
	return map[string]any{
		"clusterName":          adapter.RuntimeResourceName(spec),
		"rwServiceName":        adapter.RWServiceName(spec),
		"connectionSecretName": adapter.ConnectionSecretName(spec),
		"schemaCopyJobName":    SchemaCopyJobName(spec),
	}
}

func (adapter PostgresCloudNativePGRuntime) ProvisioningMessage(spec BranchSpec) string {
	return fmt.Sprintf("branch CloudNativePG cluster %s is not ready yet", adapter.RuntimeResourceName(spec))
}

func (adapter PostgresCloudNativePGRuntime) BuildCluster(spec BranchSpec, branch *unstructured.Unstructured) *unstructured.Unstructured {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(CloudNativePGClusterGVK)
	cluster.SetName(adapter.RuntimeResourceName(spec))
	cluster.SetNamespace(spec.Namespace)
	cluster.SetLabels(childLabels(spec, adapter))
	cluster.SetOwnerReferences(ownerRefs(branch))
	podMonitor := false
	if spec.PodMonitorSet {
		podMonitor = spec.PodMonitor
	}
	cluster.Object["spec"] = map[string]any{
		"instances": 1,
		"imageName": DefaultImage,
		"storage": map[string]any{
			"storageClass": spec.StorageClass,
			"size":         spec.StorageSize,
		},
		"monitoring": map[string]any{
			"enablePodMonitor": podMonitor,
		},
		"bootstrap": map[string]any{
			"initdb": map[string]any{
				"database": spec.DatabaseName,
				"owner":    spec.Owner,
			},
		},
	}
	return cluster
}

func BuildCluster(spec BranchSpec, branch *unstructured.Unstructured) *unstructured.Unstructured {
	return PostgresCloudNativePGRuntime{}.BuildCluster(spec, branch)
}

func BuildSchemaCopyJob(spec BranchSpec, sourceSecretName string, branch *unstructured.Unstructured) *batchv1.Job {
	return PostgresCloudNativePGRuntime{}.BuildSchemaCopyJob(spec, sourceSecretName, branch)
}

func ClusterName(spec BranchSpec) string {
	return PostgresCloudNativePGRuntime{}.RuntimeResourceName(spec)
}

func ConnectionSecretName(spec BranchSpec) string {
	return PostgresCloudNativePGRuntime{}.ConnectionSecretName(spec)
}

func reconcileUnstructured(ctx context.Context, c client.Client, desired *unstructured.Unstructured) error {
	current := &unstructured.Unstructured{}
	current.SetGroupVersionKind(desired.GroupVersionKind())
	err := c.Get(ctx, types.NamespacedName{Namespace: desired.GetNamespace(), Name: desired.GetName()}, current)
	if apierrors.IsNotFound(err) {
		return c.Create(ctx, desired)
	}
	return err
}
