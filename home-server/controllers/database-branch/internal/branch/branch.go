package branch

import (
	"context"
	"fmt"
	"strings"
	"time"

	batchv1 "k8s.io/api/batch/v1"
	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/labels"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/apimachinery/pkg/types"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
)

const (
	Group            = "platform.kanadome.com"
	Version          = "v1alpha1"
	DatabaseBranch   = "DatabaseBranch"
	DatabaseInstance = "DatabaseInstance"
	Finalizer        = "platform.kanadome.com/databasebranch"

	DefaultMode         = "SchemaOnly"
	DefaultTTL          = 72 * time.Hour
	MinimumTTL          = time.Minute
	MaximumTTL          = 168 * time.Hour
	DefaultStorageSize  = "1Gi"
	DefaultStorageClass = "ceph-block"
	DefaultSize         = "small"
	DefaultImage        = "ghcr.io/cloudnative-pg/postgresql:17"

	BranchNameLabel    = "platform.kanadome.com/databasebranch"
	SourceNameLabel    = "platform.kanadome.com/source-databaseinstance"
	TemporaryLabel     = "platform.kanadome.com/temporary"
	AppPartOfLabel     = "database-branch"
	AppNameLabel       = "database-branch-controller"
	SchemaCopyJobLabel = "platform.kanadome.com/schema-copy-job"
)

var (
	DatabaseBranchGVK = schema.GroupVersionKind{
		Group:   Group,
		Version: Version,
		Kind:    DatabaseBranch,
	}
	DatabaseInstanceGVK = schema.GroupVersionKind{
		Group:   Group,
		Version: Version,
		Kind:    DatabaseInstance,
	}
	CloudNativePGClusterGVK = schema.GroupVersionKind{
		Group:   "postgresql.cnpg.io",
		Version: "v1",
		Kind:    "Cluster",
	}
)

type BranchSpec struct {
	Namespace        string
	Name             string
	SourceName       string
	Mode             string
	TTL              time.Duration
	CreatedAt        time.Time
	ExpiresAt        time.Time
	DatabaseName     string
	Owner            string
	StorageSize      string
	StorageClass     string
	PodMonitor       bool
	PodMonitorSet    bool
	ControllerLabels map[string]string
}

type SourceStatus struct {
	Ready                bool
	DatabaseName         string
	Owner                string
	ConnectionSecretName string
}

type Reconciler struct {
	client.Client
	Scheme             *runtime.Scheme
	WatchLabelSelector string
	Now                func() time.Time
}

func (r *Reconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	branch := &unstructured.Unstructured{}
	branch.SetGroupVersionKind(DatabaseBranchGVK)
	if err := r.Get(ctx, req.NamespacedName, branch); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}
	if !matchesWatchLabelSelector(branch.GetLabels(), r.WatchLabelSelector) {
		return ctrl.Result{}, nil
	}

	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		return ctrl.Result{}, r.setStatus(ctx, branch, statusFor(spec, "Failed", "InvalidSpec", err.Error()))
	}
	if !branch.GetCreationTimestamp().Time.IsZero() {
		spec.CreatedAt = branch.GetCreationTimestamp().Time.UTC()
		spec.ExpiresAt = spec.CreatedAt.Add(spec.TTL)
	}

	if !branch.GetDeletionTimestamp().IsZero() {
		if err := r.cleanup(ctx, spec); err != nil {
			return ctrl.Result{}, err
		}
		if controllerutil.ContainsFinalizer(branch, Finalizer) {
			controllerutil.RemoveFinalizer(branch, Finalizer)
			err := r.Update(ctx, branch)
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
		return ctrl.Result{}, nil
	}

	if !controllerutil.ContainsFinalizer(branch, Finalizer) {
		controllerutil.AddFinalizer(branch, Finalizer)
		if err := r.Update(ctx, branch); err != nil {
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
		return ctrl.Result{Requeue: true}, nil
	}

	now := r.now()
	expiresAt := spec.ExpiresAt
	if !expiresAt.IsZero() && !now.Before(expiresAt) {
		if err := r.cleanup(ctx, spec); err != nil {
			return ctrl.Result{}, err
		}
		if err := r.setStatus(ctx, branch, statusFor(spec, "Expired", "TTLExpired", "DatabaseBranch TTL has expired")); err != nil {
			return ctrl.Result{}, err
		}
		return ctrl.Result{}, r.removeFinalizer(ctx, req.NamespacedName)
	}

	source := &unstructured.Unstructured{}
	source.SetGroupVersionKind(DatabaseInstanceGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: spec.SourceName}, source); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, branch, statusFor(spec, "Failed", "SourceNotFound", fmt.Sprintf("DatabaseInstance/%s was not found", spec.SourceName)))
	}
	sourceStatus := SourceStatusFromUnstructured(source)
	if !sourceStatus.Ready {
		return ctrl.Result{RequeueAfter: 20 * time.Second}, r.setStatus(ctx, branch, statusFor(spec, "Pending", "SourceNotReady", fmt.Sprintf("DatabaseInstance/%s is not ready", spec.SourceName)))
	}
	if spec.DatabaseName == "" {
		spec.DatabaseName = sourceStatus.DatabaseName
	}
	if spec.Owner == "" {
		spec.Owner = sourceStatus.Owner
	}
	if sourceStatus.ConnectionSecretName == "" {
		return ctrl.Result{}, r.setStatus(ctx, branch, statusFor(spec, "Failed", "SourceSecretMissing", "source DatabaseInstance status does not expose a connection Secret"))
	}

	cluster := BuildCluster(spec, branch)
	if err := r.reconcileCluster(ctx, cluster); err != nil {
		return ctrl.Result{}, err
	}
	if ready, err := r.clusterReady(ctx, spec); err != nil {
		return ctrl.Result{}, err
	} else if !ready {
		return ctrl.Result{RequeueAfter: 20 * time.Second}, r.setStatus(ctx, branch, statusFor(spec, "Provisioning", "ClusterProvisioning", "branch CloudNativePG cluster is not ready yet"))
	}

	if err := r.ensureSecretExists(ctx, spec.Namespace, ConnectionSecretName(spec)); err != nil {
		if apierrors.IsNotFound(err) {
			return ctrl.Result{RequeueAfter: 10 * time.Second}, r.setStatus(ctx, branch, statusFor(spec, "Provisioning", "TargetSecretMissing", "branch connection Secret is not ready yet"))
		}
		return ctrl.Result{}, err
	}

	job := BuildSchemaCopyJob(spec, sourceStatus.ConnectionSecretName, branch)
	if err := r.reconcileJob(ctx, job); err != nil {
		return ctrl.Result{}, err
	}
	phase, reason, message, err := r.jobPhase(ctx, job)
	if err != nil {
		return ctrl.Result{}, err
	}
	if phase != "Ready" {
		return ctrl.Result{RequeueAfter: 10 * time.Second}, r.setStatus(ctx, branch, statusFor(spec, phase, reason, message))
	}

	requeueAfter := time.Until(expiresAt)
	if requeueAfter < time.Second {
		requeueAfter = time.Second
	}
	return ctrl.Result{RequeueAfter: requeueAfter}, r.setStatus(ctx, branch, statusFor(spec, "Ready", "SchemaCopied", "branch database is ready"))
}

func SpecFromUnstructured(obj *unstructured.Unstructured) (BranchSpec, error) {
	sourceName, _, _ := unstructured.NestedString(obj.Object, "spec", "sourceRef", "name")
	if sourceName == "" {
		return BranchSpec{}, fmt.Errorf("spec.sourceRef.name is required")
	}
	mode, _, _ := unstructured.NestedString(obj.Object, "spec", "mode")
	if mode == "" {
		mode = DefaultMode
	}
	if mode != DefaultMode {
		return BranchSpec{}, fmt.Errorf("unsupported mode %q", mode)
	}
	ttlText, _, _ := unstructured.NestedString(obj.Object, "spec", "ttl")
	if ttlText == "" {
		ttlText = DefaultTTL.String()
	}
	ttl, err := time.ParseDuration(ttlText)
	if err != nil {
		return BranchSpec{}, fmt.Errorf("invalid ttl %q: %w", ttlText, err)
	}
	if ttl < MinimumTTL || ttl > MaximumTTL {
		return BranchSpec{}, fmt.Errorf("ttl must be between %s and %s", MinimumTTL, MaximumTTL)
	}
	databaseName, _, _ := unstructured.NestedString(obj.Object, "spec", "database", "name")
	owner, _, _ := unstructured.NestedString(obj.Object, "spec", "database", "owner")
	storageSize, _, _ := unstructured.NestedString(obj.Object, "spec", "storage", "size")
	if storageSize == "" {
		storageSize = DefaultStorageSize
	}
	storageClass, _, _ := unstructured.NestedString(obj.Object, "spec", "storage", "storageClass")
	if storageClass == "" {
		storageClass = DefaultStorageClass
	}
	podMonitor, podMonitorSet, _ := unstructured.NestedBool(obj.Object, "spec", "monitoring", "podMonitorEnabled")

	return BranchSpec{
		Namespace:        obj.GetNamespace(),
		Name:             obj.GetName(),
		SourceName:       sourceName,
		Mode:             mode,
		TTL:              ttl,
		DatabaseName:     databaseName,
		Owner:            owner,
		StorageSize:      storageSize,
		StorageClass:     storageClass,
		PodMonitor:       podMonitor,
		PodMonitorSet:    podMonitorSet,
		ControllerLabels: obj.GetLabels(),
	}, nil
}

func SourceStatusFromUnstructured(obj *unstructured.Unstructured) SourceStatus {
	ready, _, _ := unstructured.NestedBool(obj.Object, "status", "ready")
	databaseName, _, _ := unstructured.NestedString(obj.Object, "status", "databaseName")
	owner, _, _ := unstructured.NestedString(obj.Object, "status", "owner")
	connectionSecretName, _, _ := unstructured.NestedString(obj.Object, "status", "connectionSecretName")
	return SourceStatus{
		Ready:                ready,
		DatabaseName:         databaseName,
		Owner:                owner,
		ConnectionSecretName: connectionSecretName,
	}
}

func BuildCluster(spec BranchSpec, branch *unstructured.Unstructured) *unstructured.Unstructured {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(CloudNativePGClusterGVK)
	cluster.SetName(ClusterName(spec))
	cluster.SetNamespace(spec.Namespace)
	cluster.SetLabels(childLabels(spec))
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

func BuildSchemaCopyJob(spec BranchSpec, sourceSecretName string, branch *unstructured.Unstructured) *batchv1.Job {
	name := SchemaCopyJobName(spec)
	labels := childLabels(spec)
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
										LocalObjectReference: corev1.LocalObjectReference{Name: ConnectionSecretName(spec)},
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

func ClusterName(spec BranchSpec) string {
	return boundedDNSLabel(fmt.Sprintf("%s-pg", spec.Name), 52)
}

func SchemaCopyJobName(spec BranchSpec) string {
	return boundedDNSLabel(fmt.Sprintf("%s-schema-copy", spec.Name), 63)
}

func ConnectionSecretName(spec BranchSpec) string {
	return boundedDNSLabel(fmt.Sprintf("%s-%s", ClusterName(spec), spec.Owner), 63)
}

func childLabels(spec BranchSpec) map[string]string {
	return map[string]string{
		"app.kubernetes.io/name":    AppNameLabel,
		"app.kubernetes.io/part-of": AppPartOfLabel,
		BranchNameLabel:             spec.Name,
		SourceNameLabel:             spec.SourceName,
		TemporaryLabel:              "true",
	}
}

func ownerRefs(branch *unstructured.Unstructured) []metav1.OwnerReference {
	blockOwnerDeletion := true
	controller := true
	return []metav1.OwnerReference{
		{
			APIVersion:         branch.GetAPIVersion(),
			Kind:               branch.GetKind(),
			Name:               branch.GetName(),
			UID:                branch.GetUID(),
			BlockOwnerDeletion: &blockOwnerDeletion,
			Controller:         &controller,
		},
	}
}

func (r *Reconciler) reconcileCluster(ctx context.Context, desired *unstructured.Unstructured) error {
	current := &unstructured.Unstructured{}
	current.SetGroupVersionKind(CloudNativePGClusterGVK)
	err := r.Get(ctx, types.NamespacedName{Namespace: desired.GetNamespace(), Name: desired.GetName()}, current)
	if apierrors.IsNotFound(err) {
		return r.Create(ctx, desired)
	}
	return err
}

func (r *Reconciler) reconcileJob(ctx context.Context, desired *batchv1.Job) error {
	current := &batchv1.Job{}
	err := r.Get(ctx, types.NamespacedName{Namespace: desired.Namespace, Name: desired.Name}, current)
	if apierrors.IsNotFound(err) {
		return r.Create(ctx, desired)
	}
	return err
}

func (r *Reconciler) clusterReady(ctx context.Context, spec BranchSpec) (bool, error) {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(CloudNativePGClusterGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: ClusterName(spec)}, cluster); err != nil {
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

func (r *Reconciler) ensureSecretExists(ctx context.Context, namespace, name string) error {
	secret := &corev1.Secret{}
	return r.Get(ctx, types.NamespacedName{Namespace: namespace, Name: name}, secret)
}

func (r *Reconciler) jobPhase(ctx context.Context, job *batchv1.Job) (string, string, string, error) {
	current := &batchv1.Job{}
	if err := r.Get(ctx, types.NamespacedName{Namespace: job.Namespace, Name: job.Name}, current); err != nil {
		return "", "", "", err
	}
	for _, condition := range current.Status.Conditions {
		if condition.Type == batchv1.JobComplete && condition.Status == corev1.ConditionTrue {
			return "Ready", "SchemaCopied", fmt.Sprintf("Job/%s completed", job.Name), nil
		}
		if condition.Type == batchv1.JobFailed && condition.Status == corev1.ConditionTrue {
			return "Failed", "SchemaCopyFailed", condition.Message, nil
		}
	}
	return "CopyingSchema", "SchemaCopyRunning", fmt.Sprintf("Job/%s is running", job.Name), nil
}

func (r *Reconciler) cleanup(ctx context.Context, spec BranchSpec) error {
	job := &batchv1.Job{}
	if err := r.deleteIfExists(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: SchemaCopyJobName(spec)}, job); err != nil {
		return err
	}
	if err := r.deletePodsForBranch(ctx, spec); err != nil {
		return err
	}
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(CloudNativePGClusterGVK)
	if err := r.deleteIfExists(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: ClusterName(spec)}, cluster); err != nil {
		return err
	}
	for _, name := range []string{
		ConnectionSecretName(spec),
		fmt.Sprintf("%s-ca", ClusterName(spec)),
		fmt.Sprintf("%s-replication", ClusterName(spec)),
		fmt.Sprintf("%s-server", ClusterName(spec)),
	} {
		secret := &corev1.Secret{}
		if err := r.deleteIfExists(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: name}, secret); err != nil {
			return err
		}
	}
	for _, name := range []string{
		fmt.Sprintf("%s-r", ClusterName(spec)),
		fmt.Sprintf("%s-ro", ClusterName(spec)),
		fmt.Sprintf("%s-rw", ClusterName(spec)),
	} {
		service := &corev1.Service{}
		if err := r.deleteIfExists(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: name}, service); err != nil {
			return err
		}
	}
	for _, name := range []string{fmt.Sprintf("%s-1", ClusterName(spec))} {
		pvc := &corev1.PersistentVolumeClaim{}
		if err := r.deleteIfExists(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: name}, pvc); err != nil {
			return err
		}
		pod := &corev1.Pod{}
		if err := r.deleteIfExists(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: name}, pod); err != nil {
			return err
		}
	}
	return nil
}

func (r *Reconciler) deleteIfExists(ctx context.Context, key types.NamespacedName, obj client.Object) error {
	if err := r.Get(ctx, key, obj); err != nil {
		return client.IgnoreNotFound(err)
	}
	return client.IgnoreNotFound(r.Delete(ctx, obj))
}

func (r *Reconciler) removeFinalizer(ctx context.Context, key types.NamespacedName) error {
	branch := &unstructured.Unstructured{}
	branch.SetGroupVersionKind(DatabaseBranchGVK)
	if err := r.Get(ctx, key, branch); err != nil {
		return client.IgnoreNotFound(err)
	}
	if !controllerutil.ContainsFinalizer(branch, Finalizer) {
		return nil
	}
	controllerutil.RemoveFinalizer(branch, Finalizer)
	err := r.Update(ctx, branch)
	if apierrors.IsConflict(err) {
		return nil
	}
	return err
}

func (r *Reconciler) deletePodsForBranch(ctx context.Context, spec BranchSpec) error {
	pods := &corev1.PodList{}
	if err := r.List(ctx, pods, client.InNamespace(spec.Namespace), client.MatchingLabels{
		BranchNameLabel: spec.Name,
	}); err != nil {
		return err
	}
	for i := range pods.Items {
		if err := client.IgnoreNotFound(r.Delete(ctx, &pods.Items[i])); err != nil {
			return err
		}
	}
	return nil
}

func statusFor(spec BranchSpec, phase, reason, message string) map[string]any {
	now := time.Now().UTC().Format(time.RFC3339)
	expiresAt := ""
	if !spec.ExpiresAt.IsZero() {
		expiresAt = spec.ExpiresAt.UTC().Format(time.RFC3339)
	} else if spec.TTL > 0 {
		expiresAt = time.Now().UTC().Add(spec.TTL).Format(time.RFC3339)
	}
	status := map[string]any{
		"phase":                  phase,
		"reason":                 reason,
		"message":                message,
		"sourceDatabaseInstance": spec.SourceName,
		"clusterName":            ClusterName(spec),
		"rwServiceName":          fmt.Sprintf("%s-rw", ClusterName(spec)),
		"connectionSecretName":   ConnectionSecretName(spec),
		"schemaCopyJobName":      SchemaCopyJobName(spec),
		"observedTTL":            spec.TTL.String(),
		"lastTransitionTime":     now,
		"conditions": []any{
			map[string]any{
				"type":               "Ready",
				"status":             map[bool]string{true: "True", false: "False"}[phase == "Ready"],
				"reason":             reason,
				"message":            message,
				"lastTransitionTime": now,
			},
			map[string]any{
				"type":               "Expired",
				"status":             map[bool]string{true: "True", false: "False"}[phase == "Expired"],
				"reason":             reason,
				"message":            message,
				"lastTransitionTime": now,
			},
		},
	}
	if expiresAt != "" {
		status["expiresAt"] = expiresAt
	}
	return status
}

func (r *Reconciler) setStatus(ctx context.Context, branch *unstructured.Unstructured, status map[string]any) error {
	if err := unstructured.SetNestedMap(branch.Object, status, "status"); err != nil {
		return err
	}
	err := r.Status().Update(ctx, branch)
	if apierrors.IsConflict(err) {
		return nil
	}
	return err
}

func (r *Reconciler) SetupWithManager(mgr ctrl.Manager) error {
	branch := &unstructured.Unstructured{}
	branch.SetGroupVersionKind(DatabaseBranchGVK)
	return ctrl.NewControllerManagedBy(mgr).
		Named("databasebranch").
		For(branch).
		Complete(r)
}

func (r *Reconciler) now() time.Time {
	if r.Now != nil {
		return r.Now()
	}
	return time.Now()
}

func matchesWatchLabelSelector(objectLabels map[string]string, selector string) bool {
	if selector == "" {
		return true
	}
	parsed, err := labels.Parse(selector)
	if err != nil {
		return false
	}
	return parsed.Matches(labels.Set(objectLabels))
}

func boundedDNSLabel(value string, maxLen int) string {
	label := sanitizeDNSLabel(value)
	if len(label) > maxLen {
		label = strings.TrimRight(label[:maxLen], "-")
	}
	if label == "" {
		return "db"
	}
	return label
}

func sanitizeDNSLabel(value string) string {
	value = strings.ToLower(strings.ReplaceAll(value, "_", "-"))
	var builder strings.Builder
	lastDash := false
	for _, r := range value {
		valid := (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9')
		if valid {
			builder.WriteRune(r)
			lastDash = false
			continue
		}
		if !lastDash {
			builder.WriteByte('-')
			lastDash = true
		}
	}
	return strings.Trim(builder.String(), "-")
}

func ptr[T any](value T) *T {
	return &value
}
