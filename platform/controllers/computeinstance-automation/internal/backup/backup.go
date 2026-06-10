package backup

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
	Group                    = "platform.kanadome.com"
	Version                  = "v1alpha1"
	BackupKind               = "ComputeInstanceBackup"
	ComputeInstanceKind      = "ComputeInstance"
	Finalizer                = "platform.kanadome.com/computeinstance-backup"
	DefaultControllerNS      = "computeinstance-automation"
	DefaultRunnerServiceAcct = "computeinstance-backup"
	DefaultRunnerImage       = "alpine/k8s:1.34.1"
	DefaultRunnerScript      = "/opt/computeinstance-backup/computeinstance-backup.sh"
	ConfigMapName            = "computeinstance-backup-scripts"
	BackupNameLabel          = "platform.kanadome.com/computeinstance-backup"
	BackupNamespaceLabel     = "platform.kanadome.com/computeinstance-backup-namespace"
	AppPartOfLabel           = "computeinstance-backup-automation"
	AppNameLabel             = "computeinstance-backup"
	VeleroNamespace          = "velero"
)

var (
	BackupGVK = schema.GroupVersionKind{
		Group:   Group,
		Version: Version,
		Kind:    BackupKind,
	}
	ComputeInstanceGVK = schema.GroupVersionKind{
		Group:   Group,
		Version: Version,
		Kind:    ComputeInstanceKind,
	}
	VeleroBackupGVK = schema.GroupVersionKind{
		Group:   "velero.io",
		Version: "v1",
		Kind:    "Backup",
	}
	KubeVirtVMIGVK = schema.GroupVersionKind{
		Group:   "kubevirt.io",
		Version: "v1",
		Kind:    "VirtualMachineInstance",
	}
)

type BackupSpec struct {
	Namespace   string
	Name        string
	TargetName  string
	Mode        string
	PowerPolicy string
	Retention   string
}

type SourceSpec struct {
	TargetUID              string
	RootPVC                string
	Image                  string
	Size                   string
	SSHUsername            string
	SSHPublicKeySecretName string
}

type RunnerJobSpec struct {
	BackupSpec
	VeleroBackupName string
	RunnerJobName    string
	SourceSpec
	RequireStopped bool
	RestartAfter   bool
}

type Reconciler struct {
	client.Client
	Scheme              *runtime.Scheme
	ControllerNamespace string
	RunnerServiceAcct   string
	RunnerImage         string
	RunnerScript        string
	WatchLabelSelector  string
}

func (r *Reconciler) defaults() {
	if r.ControllerNamespace == "" {
		r.ControllerNamespace = DefaultControllerNS
	}
	if r.RunnerServiceAcct == "" {
		r.RunnerServiceAcct = DefaultRunnerServiceAcct
	}
	if r.RunnerImage == "" {
		r.RunnerImage = DefaultRunnerImage
	}
	if r.RunnerScript == "" {
		r.RunnerScript = DefaultRunnerScript
	}
}

func BackupName(namespace, name string) string {
	return boundedName(fmt.Sprintf("computeinstancebackup-%s-%s", namespace, name), 63)
}

func RunnerJobName(namespace, name string) string {
	return boundedName(fmt.Sprintf("cib-%s-%s", namespace, name), 63)
}

func boundedName(value string, maxLen int) string {
	value = sanitizeDNSLabel(value)
	if len(value) > maxLen {
		value = strings.TrimRight(value[:maxLen], "-")
	}
	return strings.TrimRight(value, "-")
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

func BuildRunnerJob(spec RunnerJobSpec, controllerNamespace, serviceAccount, image, script string) (*batchv1.Job, error) {
	if err := validateRunnerJobSpec(spec); err != nil {
		return nil, err
	}
	if controllerNamespace == "" {
		controllerNamespace = DefaultControllerNS
	}
	if serviceAccount == "" {
		serviceAccount = DefaultRunnerServiceAcct
	}
	if image == "" {
		image = DefaultRunnerImage
	}
	if script == "" {
		script = DefaultRunnerScript
	}
	if spec.Retention == "" {
		spec.Retention = "168h"
	}
	if spec.RunnerJobName == "" {
		spec.RunnerJobName = RunnerJobName(spec.Namespace, spec.Name)
	}
	if spec.VeleroBackupName == "" {
		spec.VeleroBackupName = BackupName(spec.Namespace, spec.Name)
	}

	labels := map[string]string{
		"app.kubernetes.io/name":    AppNameLabel,
		"app.kubernetes.io/part-of": AppPartOfLabel,
		BackupNameLabel:             spec.Name,
		BackupNamespaceLabel:        spec.Namespace,
	}
	nonRoot := true
	user := int64(1001)
	fsGroup := int64(1001)
	allowPrivilegeEscalation := false
	readOnlyRootFilesystem := true

	return &batchv1.Job{
		ObjectMeta: metav1.ObjectMeta{
			Name:      spec.RunnerJobName,
			Namespace: controllerNamespace,
			Labels:    labels,
		},
		Spec: batchv1.JobSpec{
			BackoffLimit: ptr(int32(0)),
			Template: corev1.PodTemplateSpec{
				ObjectMeta: metav1.ObjectMeta{Labels: labels},
				Spec: corev1.PodSpec{
					ServiceAccountName:           serviceAccount,
					AutomountServiceAccountToken: ptr(true),
					RestartPolicy:                corev1.RestartPolicyNever,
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
							Name:            "backup",
							Image:           image,
							ImagePullPolicy: corev1.PullIfNotPresent,
							Command:         []string{"/bin/bash", script},
							Env: []corev1.EnvVar{
								{Name: "HOME", Value: "/tmp"},
								{Name: "COMPUTEINSTANCE_BACKUP_NAMESPACE", Value: spec.Namespace},
								{Name: "COMPUTEINSTANCE_BACKUP_NAME", Value: spec.TargetName},
								{Name: "COMPUTEINSTANCE_BACKUP_BACKUP_NAME", Value: spec.VeleroBackupName},
								{Name: "COMPUTEINSTANCE_BACKUP_RETENTION", Value: spec.Retention},
								{Name: "COMPUTEINSTANCE_BACKUP_MODE", Value: spec.Mode},
								{Name: "COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED", Value: "true"},
								{Name: "COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED", Value: fmt.Sprintf("%t", spec.RequireStopped)},
								{Name: "COMPUTEINSTANCE_BACKUP_RESTART_AFTER", Value: fmt.Sprintf("%t", spec.RestartAfter)},
								{Name: "COMPUTEINSTANCE_BACKUP_SNAPSHOT_HELPER_POD", Value: spec.RunnerJobName},
							},
							SecurityContext: &corev1.SecurityContext{
								AllowPrivilegeEscalation: &allowPrivilegeEscalation,
								ReadOnlyRootFilesystem:   &readOnlyRootFilesystem,
								Capabilities: &corev1.Capabilities{
									Drop: []corev1.Capability{"ALL"},
								},
							},
							VolumeMounts: []corev1.VolumeMount{
								{Name: "scripts", MountPath: "/opt/computeinstance-backup", ReadOnly: true},
								{Name: "tmp", MountPath: "/tmp"},
							},
						},
					},
					Volumes: []corev1.Volume{
						{
							Name: "scripts",
							VolumeSource: corev1.VolumeSource{
								ConfigMap: &corev1.ConfigMapVolumeSource{
									LocalObjectReference: corev1.LocalObjectReference{Name: ConfigMapName},
									DefaultMode:          ptr(int32(0555)),
								},
							},
						},
						{Name: "tmp", VolumeSource: corev1.VolumeSource{EmptyDir: &corev1.EmptyDirVolumeSource{}}},
					},
				},
			},
		},
	}, nil
}

func validateRunnerJobSpec(spec RunnerJobSpec) error {
	switch {
	case spec.Namespace == "":
		return fmt.Errorf("backup namespace is required")
	case spec.Name == "":
		return fmt.Errorf("backup request name is required")
	case spec.TargetName == "":
		return fmt.Errorf("target name is required")
	case spec.Mode != "StoppedSnapshot" && spec.Mode != "OnlineSnapshot":
		return fmt.Errorf("unsupported mode %q", spec.Mode)
	case spec.PowerPolicy != "RequireStopped" && spec.PowerPolicy != "AutoStopStart" && spec.PowerPolicy != "SnapshotOnly":
		return fmt.Errorf("unsupported powerPolicy %q", spec.PowerPolicy)
	case spec.Mode == "OnlineSnapshot" && spec.PowerPolicy != "SnapshotOnly":
		return fmt.Errorf("OnlineSnapshot requires powerPolicy SnapshotOnly")
	case spec.Mode == "StoppedSnapshot" && spec.PowerPolicy == "SnapshotOnly":
		return fmt.Errorf("SnapshotOnly is only valid with OnlineSnapshot")
	}
	return nil
}

func SpecFromUnstructured(obj *unstructured.Unstructured) BackupSpec {
	targetName, _, _ := unstructured.NestedString(obj.Object, "spec", "targetRef", "name")
	mode, _, _ := unstructured.NestedString(obj.Object, "spec", "mode")
	powerPolicy, _, _ := unstructured.NestedString(obj.Object, "spec", "powerPolicy")
	retention, _, _ := unstructured.NestedString(obj.Object, "spec", "retention")
	if mode == "" {
		mode = "StoppedSnapshot"
	}
	if powerPolicy == "" {
		powerPolicy = "RequireStopped"
	}
	if retention == "" {
		retention = "168h"
	}
	return BackupSpec{
		Namespace:   obj.GetNamespace(),
		Name:        obj.GetName(),
		TargetName:  targetName,
		Mode:        mode,
		PowerPolicy: powerPolicy,
		Retention:   retention,
	}
}

func PowerPolicyBooleans(powerPolicy string) (requireStopped bool, restartAfter bool) {
	switch powerPolicy {
	case "AutoStopStart":
		return false, true
	case "SnapshotOnly":
		return false, false
	default:
		return true, false
	}
}

func (r *Reconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	r.defaults()

	backup := &unstructured.Unstructured{}
	backup.SetGroupVersionKind(BackupGVK)
	if err := r.Get(ctx, req.NamespacedName, backup); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}
	if !matchesWatchLabelSelector(backup.GetLabels(), r.WatchLabelSelector) {
		return ctrl.Result{}, nil
	}

	spec := SpecFromUnstructured(backup)
	if !backup.GetDeletionTimestamp().IsZero() {
		if err := r.deleteRunnerJob(ctx, spec); err != nil {
			return ctrl.Result{}, err
		}
		if controllerutil.ContainsFinalizer(backup, Finalizer) {
			controllerutil.RemoveFinalizer(backup, Finalizer)
			err := r.Update(ctx, backup)
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
		return ctrl.Result{}, nil
	}

	if !controllerutil.ContainsFinalizer(backup, Finalizer) {
		controllerutil.AddFinalizer(backup, Finalizer)
		if err := r.Update(ctx, backup); err != nil {
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
	}

	phase, _, _ := unstructured.NestedString(backup.Object, "status", "phase")
	if phase == "Completed" || phase == "Failed" {
		return ctrl.Result{}, nil
	}
	if err := validateRunnerJobSpec(RunnerJobSpec{BackupSpec: spec}); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, backup, "Failed", "InvalidSpec", err.Error(), nil)
	}

	if err := r.setStatus(ctx, backup, "Validating", "Validating", "Validating target ComputeInstance", nil); err != nil {
		return ctrl.Result{}, err
	}

	source, err := r.sourceSpec(ctx, spec)
	if err != nil {
		return ctrl.Result{}, r.setStatus(ctx, backup, "Failed", "InvalidSource", err.Error(), nil)
	}
	requireStopped, restartAfter := PowerPolicyBooleans(spec.PowerPolicy)
	runnerSpec := RunnerJobSpec{
		BackupSpec:       spec,
		VeleroBackupName: BackupName(spec.Namespace, spec.Name),
		RunnerJobName:    RunnerJobName(spec.Namespace, spec.Name),
		SourceSpec:       source,
		RequireStopped:   requireStopped,
		RestartAfter:     restartAfter,
	}
	if err := r.setStatus(ctx, backup, "Validating", "Validating", "Validating target ComputeInstance", statusSourceAndJob(runnerSpec)); err != nil {
		return ctrl.Result{}, err
	}

	job, err := BuildRunnerJob(runnerSpec, r.ControllerNamespace, r.RunnerServiceAcct, r.RunnerImage, r.RunnerScript)
	if err != nil {
		return ctrl.Result{}, r.setStatus(ctx, backup, "Failed", "InvalidSpec", err.Error(), nil)
	}
	currentJob := &batchv1.Job{}
	err = r.Get(ctx, types.NamespacedName{Namespace: job.Namespace, Name: job.Name}, currentJob)
	if apierrors.IsNotFound(err) {
		if err := r.Create(ctx, job); err != nil {
			return ctrl.Result{}, err
		}
		return ctrl.Result{RequeueAfter: 30 * time.Second}, r.setStatus(ctx, backup, "Running", "Running", fmt.Sprintf("Runner Job/%s is running", job.Name), statusSourceAndJob(runnerSpec))
	}
	if err != nil {
		return ctrl.Result{}, err
	}
	if currentJob.Status.Failed > 0 {
		return ctrl.Result{}, r.setStatus(ctx, backup, "Failed", "RunnerJobFailed", fmt.Sprintf("Runner Job/%s failed", job.Name), nil)
	}
	if currentJob.Status.Succeeded < 1 {
		return ctrl.Result{RequeueAfter: 30 * time.Second}, r.setStatus(ctx, backup, "Running", "Running", fmt.Sprintf("Runner Job/%s is running", job.Name), nil)
	}

	veleroBackup := &unstructured.Unstructured{}
	veleroBackup.SetGroupVersionKind(VeleroBackupGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: VeleroNamespace, Name: runnerSpec.VeleroBackupName}, veleroBackup); err != nil {
		return ctrl.Result{RequeueAfter: 30 * time.Second}, nil
	}
	veleroPhase, _, _ := unstructured.NestedString(veleroBackup.Object, "status", "phase")
	csiSnapshots, _, _ := unstructured.NestedInt64(veleroBackup.Object, "status", "csiVolumeSnapshotsCompleted")
	if veleroPhase == "Failed" || veleroPhase == "PartiallyFailed" {
		return ctrl.Result{}, r.setStatus(ctx, backup, "Failed", "VeleroBackupFailed", fmt.Sprintf("Velero Backup/%s phase is %s", runnerSpec.VeleroBackupName, veleroPhase), nil)
	}
	if veleroPhase != "Completed" {
		return ctrl.Result{RequeueAfter: 30 * time.Second}, nil
	}
	if csiSnapshots < 1 {
		return ctrl.Result{}, r.setStatus(ctx, backup, "Failed", "MissingCSISnapshot", fmt.Sprintf("Velero Backup/%s completed %d CSI snapshots", runnerSpec.VeleroBackupName, csiSnapshots), nil)
	}

	return ctrl.Result{}, r.setStatus(ctx, backup, "Completed", "Completed", fmt.Sprintf("Velero Backup/%s completed with %d CSI snapshot(s)", runnerSpec.VeleroBackupName, csiSnapshots), map[string]any{
		"csiSnapshotCount": csiSnapshots,
		"completedAt":      metav1.Now().Format(time.RFC3339),
	})
}

func (r *Reconciler) sourceSpec(ctx context.Context, spec BackupSpec) (SourceSpec, error) {
	target := &unstructured.Unstructured{}
	target.SetGroupVersionKind(ComputeInstanceGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: spec.TargetName}, target); err != nil {
		if apierrors.IsNotFound(err) {
			return SourceSpec{}, fmt.Errorf("ComputeInstance/%s was not found", spec.TargetName)
		}
		return SourceSpec{}, err
	}
	rootPVC, _, _ := unstructured.NestedString(target.Object, "status", "rootPVC")
	image, _, _ := unstructured.NestedString(target.Object, "spec", "image")
	size, _, _ := unstructured.NestedString(target.Object, "spec", "size")
	sshUsername, _, _ := unstructured.NestedString(target.Object, "spec", "access", "ssh", "username")
	sshSecret, _, _ := unstructured.NestedString(target.Object, "spec", "access", "ssh", "publicKeySecretRef", "name")
	if rootPVC == "" {
		return SourceSpec{}, fmt.Errorf("ComputeInstance/%s does not report status.rootPVC", spec.TargetName)
	}
	if sshUsername == "" || sshSecret == "" {
		return SourceSpec{}, fmt.Errorf("ComputeInstance/%s must define SSH username and publicKeySecretRef", spec.TargetName)
	}
	if image == "" {
		image = "debian-12"
	}
	if size == "" {
		size = "small"
	}

	pvc := &corev1.PersistentVolumeClaim{}
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: rootPVC}, pvc); err != nil {
		if apierrors.IsNotFound(err) {
			return SourceSpec{}, fmt.Errorf("PVC/%s was not found", rootPVC)
		}
		return SourceSpec{}, err
	}
	if pvc.Status.Phase != corev1.ClaimBound {
		return SourceSpec{}, fmt.Errorf("PVC/%s phase is %s", rootPVC, valueOrMissing(string(pvc.Status.Phase)))
	}

	vmi := &unstructured.Unstructured{}
	vmi.SetGroupVersionKind(KubeVirtVMIGVK)
	err := r.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: spec.TargetName}, vmi)
	if err != nil && !apierrors.IsNotFound(err) {
		return SourceSpec{}, err
	}
	running := err == nil
	if spec.PowerPolicy == "RequireStopped" && running {
		phase, _, _ := unstructured.NestedString(vmi.Object, "status", "phase")
		return SourceSpec{}, fmt.Errorf("VirtualMachineInstance/%s exists with phase %s", spec.TargetName, valueOrMissing(phase))
	}
	if spec.Mode == "OnlineSnapshot" && !running {
		return SourceSpec{}, fmt.Errorf("OnlineSnapshot requires a running VirtualMachineInstance/%s", spec.TargetName)
	}

	return SourceSpec{
		TargetUID:              string(target.GetUID()),
		RootPVC:                rootPVC,
		Image:                  image,
		Size:                   size,
		SSHUsername:            sshUsername,
		SSHPublicKeySecretName: sshSecret,
	}, nil
}

func statusSourceAndJob(spec RunnerJobSpec) map[string]any {
	startedAt := metav1.Now().Format(time.RFC3339)
	return map[string]any{
		"target": map[string]any{
			"name": spec.TargetName,
			"uid":  spec.TargetUID,
		},
		"rootPVC": spec.RootPVC,
		"sourceSpec": map[string]any{
			"image":                  spec.Image,
			"size":                   spec.Size,
			"sshUsername":            spec.SSHUsername,
			"sshPublicKeySecretName": spec.SSHPublicKeySecretName,
		},
		"runnerJobName":    spec.RunnerJobName,
		"veleroBackupName": spec.VeleroBackupName,
		"startedAt":        startedAt,
	}
}

func (r *Reconciler) setStatus(ctx context.Context, obj *unstructured.Unstructured, phase, reason, message string, extra map[string]any) error {
	now := metav1.Now().Format(time.RFC3339)
	status := map[string]any{}
	if existing, ok := obj.Object["status"].(map[string]any); ok {
		for key, value := range existing {
			status[key] = value
		}
	}
	status["phase"] = phase
	status["reason"] = reason
	status["message"] = message
	status["conditions"] = []any{
		map[string]any{
			"type":               "Ready",
			"status":             readyStatus(phase),
			"reason":             reason,
			"message":            message,
			"lastTransitionTime": now,
		},
	}
	for key, value := range extra {
		if key == "startedAt" && status["startedAt"] != nil && status["startedAt"] != "" {
			continue
		}
		status[key] = value
	}
	obj.Object["status"] = status
	err := r.Status().Update(ctx, obj)
	if apierrors.IsConflict(err) {
		return nil
	}
	return err
}

func readyStatus(phase string) string {
	if phase == "Completed" {
		return "True"
	}
	return "False"
}

func (r *Reconciler) deleteRunnerJob(ctx context.Context, spec BackupSpec) error {
	job := &batchv1.Job{
		ObjectMeta: metav1.ObjectMeta{
			Name:      RunnerJobName(spec.Namespace, spec.Name),
			Namespace: r.ControllerNamespace,
		},
	}
	err := r.Delete(ctx, job, client.PropagationPolicy(metav1.DeletePropagationBackground))
	if apierrors.IsNotFound(err) {
		return nil
	}
	return err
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

func valueOrMissing(value string) string {
	if value == "" {
		return "missing"
	}
	return value
}

func ptr[T any](value T) *T {
	return &value
}

func (r *Reconciler) SetupWithManager(mgr ctrl.Manager) error {
	backup := &unstructured.Unstructured{}
	backup.SetGroupVersionKind(BackupGVK)
	return ctrl.NewControllerManagedBy(mgr).
		For(backup).
		Named("computeinstancebackup").
		Complete(r)
}
