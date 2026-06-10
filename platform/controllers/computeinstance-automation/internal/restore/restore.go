package restore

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
	RestoreKind              = "ComputeInstanceRestore"
	BackupKind               = "ComputeInstanceBackup"
	ComputeInstanceKind      = "ComputeInstance"
	Finalizer                = "platform.kanadome.com/computeinstance-restore"
	DefaultControllerNS      = "computeinstance-automation"
	DefaultRunnerServiceAcct = "computeinstance-backup"
	DefaultRunnerImage       = "alpine/k8s:1.34.1"
	DefaultRunnerScript      = "/opt/computeinstance-backup/computeinstance-restore.sh"
	ConfigMapName            = "computeinstance-backup-scripts"
	RestoreNameLabel         = "platform.kanadome.com/computeinstance-restore"
	RestoreNamespaceLabel    = "platform.kanadome.com/computeinstance-restore-namespace"
	AppPartOfLabel           = "computeinstance-backup-automation"
	AppNameLabel             = "computeinstance-restore"
	VeleroNamespace          = "velero"
)

var (
	RestoreGVK = schema.GroupVersionKind{
		Group:   Group,
		Version: Version,
		Kind:    RestoreKind,
	}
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
	VeleroRestoreGVK = schema.GroupVersionKind{
		Group:   "velero.io",
		Version: "v1",
		Kind:    "Restore",
	}
	KubeVirtVMGVK = schema.GroupVersionKind{
		Group:   "kubevirt.io",
		Version: "v1",
		Kind:    "VirtualMachine",
	}
	KubeVirtVMIGVK = schema.GroupVersionKind{
		Group:   "kubevirt.io",
		Version: "v1",
		Kind:    "VirtualMachineInstance",
	}
)

type RestoreSpec struct {
	Namespace       string
	Name            string
	BackupName      string
	TargetNamespace string
	TargetName      string
	TargetPower     string
	TargetLAN       bool
}

type SourceSpec struct {
	VeleroBackupName       string
	ComputeInstanceName    string
	ComputeInstanceUID     string
	RootPVC                string
	Image                  string
	Size                   string
	SSHUsername            string
	SSHPublicKeySecretName string
}

type RunnerJobSpec struct {
	RestoreSpec
	SourceSpec
	VeleroRestoreName string
	RunnerJobName     string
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

func RestoreName(namespace, name string) string {
	return boundedName(fmt.Sprintf("computeinstancerestore-%s-%s", namespace, name), 63)
}

func RunnerJobName(namespace, name string) string {
	return boundedName(fmt.Sprintf("cir-%s-%s", namespace, name), 63)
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
	if spec.TargetPower == "" {
		spec.TargetPower = "Stopped"
	}
	if spec.RunnerJobName == "" {
		spec.RunnerJobName = RunnerJobName(spec.Namespace, spec.Name)
	}
	if spec.VeleroRestoreName == "" {
		spec.VeleroRestoreName = RestoreName(spec.Namespace, spec.Name)
	}

	labels := map[string]string{
		"app.kubernetes.io/name":    AppNameLabel,
		"app.kubernetes.io/part-of": AppPartOfLabel,
		RestoreNameLabel:            spec.Name,
		RestoreNamespaceLabel:       spec.Namespace,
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
							Name:            "restore",
							Image:           image,
							ImagePullPolicy: corev1.PullIfNotPresent,
							Command:         []string{"/bin/bash", script},
							Env: []corev1.EnvVar{
								{Name: "HOME", Value: "/tmp"},
								{Name: "COMPUTEINSTANCE_RESTORE_SOURCE_NAMESPACE", Value: spec.Namespace},
								{Name: "COMPUTEINSTANCE_RESTORE_BACKUP_REQUEST_NAME", Value: spec.BackupName},
								{Name: "COMPUTEINSTANCE_RESTORE_BACKUP_NAME", Value: spec.VeleroBackupName},
								{Name: "COMPUTEINSTANCE_RESTORE_SOURCE_NAME", Value: spec.ComputeInstanceName},
								{Name: "COMPUTEINSTANCE_RESTORE_SOURCE_ROOT_PVC", Value: spec.RootPVC},
								{Name: "COMPUTEINSTANCE_RESTORE_SOURCE_IMAGE", Value: spec.Image},
								{Name: "COMPUTEINSTANCE_RESTORE_SOURCE_SIZE", Value: spec.Size},
								{Name: "COMPUTEINSTANCE_RESTORE_SOURCE_SSH_USERNAME", Value: spec.SSHUsername},
								{Name: "COMPUTEINSTANCE_RESTORE_SOURCE_SSH_SECRET", Value: spec.SSHPublicKeySecretName},
								{Name: "COMPUTEINSTANCE_RESTORE_NAMESPACE", Value: spec.TargetNamespace},
								{Name: "COMPUTEINSTANCE_RESTORE_NAME", Value: spec.TargetName},
								{Name: "COMPUTEINSTANCE_RESTORE_RESTORE_NAME", Value: spec.VeleroRestoreName},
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
		return fmt.Errorf("restore namespace is required")
	case spec.Name == "":
		return fmt.Errorf("restore name is required")
	case spec.BackupName == "":
		return fmt.Errorf("backup name is required")
	case spec.VeleroBackupName == "":
		return fmt.Errorf("velero backup name is required")
	case spec.ComputeInstanceName == "":
		return fmt.Errorf("source computeinstance name is required")
	case spec.RootPVC == "":
		return fmt.Errorf("source root PVC is required")
	case spec.TargetNamespace == "":
		return fmt.Errorf("target namespace is required")
	case spec.TargetName == "":
		return fmt.Errorf("target name is required")
	case spec.TargetNamespace == spec.Namespace:
		return fmt.Errorf("target namespace must differ from restore request namespace")
	case spec.TargetPower != "" && spec.TargetPower != "Stopped":
		return fmt.Errorf("ComputeInstanceRestore MVP only supports target.power=Stopped")
	case spec.TargetLAN:
		return fmt.Errorf("ComputeInstanceRestore MVP requires target.lan.enabled=false")
	case spec.SSHUsername == "":
		return fmt.Errorf("source SSH username is required")
	case spec.SSHPublicKeySecretName == "":
		return fmt.Errorf("source SSH public key Secret name is required")
	}
	return nil
}

func RestoreSpecFromUnstructured(obj *unstructured.Unstructured) RestoreSpec {
	backupName, _, _ := unstructured.NestedString(obj.Object, "spec", "source", "backupRef", "name")
	targetNamespace, _, _ := unstructured.NestedString(obj.Object, "spec", "target", "namespace")
	targetName, _, _ := unstructured.NestedString(obj.Object, "spec", "target", "name")
	targetPower, _, _ := unstructured.NestedString(obj.Object, "spec", "target", "power")
	targetLAN, _, _ := unstructured.NestedBool(obj.Object, "spec", "target", "lan", "enabled")
	if targetPower == "" {
		targetPower = "Stopped"
	}
	return RestoreSpec{
		Namespace:       obj.GetNamespace(),
		Name:            obj.GetName(),
		BackupName:      backupName,
		TargetNamespace: targetNamespace,
		TargetName:      targetName,
		TargetPower:     targetPower,
		TargetLAN:       targetLAN,
	}
}

func SourceSpecFromBackup(backup *unstructured.Unstructured) SourceSpec {
	veleroBackupName, _, _ := unstructured.NestedString(backup.Object, "status", "veleroBackupName")
	sourceName, _, _ := unstructured.NestedString(backup.Object, "status", "target", "name")
	sourceUID, _, _ := unstructured.NestedString(backup.Object, "status", "target", "uid")
	rootPVC, _, _ := unstructured.NestedString(backup.Object, "status", "rootPVC")
	image, _, _ := unstructured.NestedString(backup.Object, "status", "sourceSpec", "image")
	size, _, _ := unstructured.NestedString(backup.Object, "status", "sourceSpec", "size")
	sshUsername, _, _ := unstructured.NestedString(backup.Object, "status", "sourceSpec", "sshUsername")
	sshSecret, _, _ := unstructured.NestedString(backup.Object, "status", "sourceSpec", "sshPublicKeySecretName")
	return SourceSpec{
		VeleroBackupName:       veleroBackupName,
		ComputeInstanceName:    sourceName,
		ComputeInstanceUID:     sourceUID,
		RootPVC:                rootPVC,
		Image:                  image,
		Size:                   size,
		SSHUsername:            sshUsername,
		SSHPublicKeySecretName: sshSecret,
	}
}

func (r *Reconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	r.defaults()

	restore := &unstructured.Unstructured{}
	restore.SetGroupVersionKind(RestoreGVK)
	if err := r.Get(ctx, req.NamespacedName, restore); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}
	if !matchesWatchLabelSelector(restore.GetLabels(), r.WatchLabelSelector) {
		return ctrl.Result{}, nil
	}

	spec := RestoreSpecFromUnstructured(restore)
	if !restore.GetDeletionTimestamp().IsZero() {
		if err := r.deleteRunnerJob(ctx, spec); err != nil {
			return ctrl.Result{}, err
		}
		if controllerutil.ContainsFinalizer(restore, Finalizer) {
			controllerutil.RemoveFinalizer(restore, Finalizer)
			err := r.Update(ctx, restore)
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
		return ctrl.Result{}, nil
	}

	if !controllerutil.ContainsFinalizer(restore, Finalizer) {
		controllerutil.AddFinalizer(restore, Finalizer)
		if err := r.Update(ctx, restore); err != nil {
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
	}

	phase, _, _ := unstructured.NestedString(restore.Object, "status", "phase")
	if phase == "Completed" || phase == "Failed" {
		return ctrl.Result{}, nil
	}
	if err := validateRestoreSpec(spec); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "InvalidSpec", err.Error(), nil)
	}

	backup := &unstructured.Unstructured{}
	backup.SetGroupVersionKind(BackupGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: spec.BackupName}, backup); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "BackupNotFound", fmt.Sprintf("ComputeInstanceBackup/%s was not found", spec.BackupName), nil)
	}
	backupPhase, _, _ := unstructured.NestedString(backup.Object, "status", "phase")
	if backupPhase != "Completed" {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "BackupNotCompleted", fmt.Sprintf("ComputeInstanceBackup/%s phase is %s", spec.BackupName, valueOrMissing(backupPhase)), nil)
	}

	source := SourceSpecFromBackup(backup)
	if err := r.fillSourceFallback(ctx, spec.Namespace, &source); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "IncompleteBackupSourceSpec", err.Error(), nil)
	}
	if source.VeleroBackupName == "" || source.ComputeInstanceName == "" || source.RootPVC == "" {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "IncompleteBackupStatus", "Backup status must include target, rootPVC, and veleroBackupName", nil)
	}

	veleroBackup := &unstructured.Unstructured{}
	veleroBackup.SetGroupVersionKind(VeleroBackupGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: VeleroNamespace, Name: source.VeleroBackupName}, veleroBackup); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "VeleroBackupNotFound", fmt.Sprintf("Velero Backup/%s was not found", source.VeleroBackupName), nil)
	}

	jobSpec := RunnerJobSpec{
		RestoreSpec:       spec,
		SourceSpec:        source,
		VeleroRestoreName: RestoreName(spec.Namespace, spec.Name),
		RunnerJobName:     RunnerJobName(spec.Namespace, spec.Name),
	}
	if _, err := BuildRunnerJob(jobSpec, r.ControllerNamespace, r.RunnerServiceAcct, r.RunnerImage, r.RunnerScript); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "InvalidSpec", err.Error(), nil)
	}
	if err := r.setStatus(ctx, restore, "Validating", "Validating", "Validating source ComputeInstanceBackup", statusSourceAndTarget(spec, source, jobSpec)); err != nil {
		return ctrl.Result{}, err
	}

	job, err := BuildRunnerJob(jobSpec, r.ControllerNamespace, r.RunnerServiceAcct, r.RunnerImage, r.RunnerScript)
	if err != nil {
		return ctrl.Result{}, err
	}
	currentJob := &batchv1.Job{}
	err = r.Get(ctx, types.NamespacedName{Namespace: job.Namespace, Name: job.Name}, currentJob)
	if apierrors.IsNotFound(err) {
		if err := r.Create(ctx, job); err != nil {
			return ctrl.Result{}, err
		}
		return ctrl.Result{RequeueAfter: 30 * time.Second}, r.setStatus(ctx, restore, "RestoringPVC", "RestoringPVC", fmt.Sprintf("Runner Job/%s is restoring the root PVC", job.Name), statusSourceAndTarget(spec, source, jobSpec))
	}
	if err != nil {
		return ctrl.Result{}, err
	}
	if currentJob.Status.Failed > 0 {
		return ctrl.Result{}, r.setStatus(ctx, restore, "Failed", "RunnerJobFailed", fmt.Sprintf("Runner Job/%s failed", job.Name), nil)
	}
	if currentJob.Status.Succeeded < 1 {
		return ctrl.Result{RequeueAfter: 30 * time.Second}, r.setStatus(ctx, restore, "RestoringPVC", "RestoringPVC", fmt.Sprintf("Runner Job/%s is restoring the root PVC", job.Name), nil)
	}

	return ctrl.Result{}, r.verifyCompletedRestore(ctx, restore, spec, source, jobSpec)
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

func validateRestoreSpec(spec RestoreSpec) error {
	switch {
	case spec.BackupName == "":
		return fmt.Errorf("spec.source.backupRef.name is required")
	case spec.TargetNamespace == "" || spec.TargetName == "":
		return fmt.Errorf("spec.target.namespace and spec.target.name are required")
	case spec.TargetNamespace == spec.Namespace:
		return fmt.Errorf("target namespace must differ from restore request namespace")
	case spec.TargetPower != "Stopped":
		return fmt.Errorf("ComputeInstanceRestore MVP only supports target.power=Stopped")
	case spec.TargetLAN:
		return fmt.Errorf("ComputeInstanceRestore MVP requires target.lan.enabled=false")
	}
	return nil
}

func (r *Reconciler) fillSourceFallback(ctx context.Context, namespace string, source *SourceSpec) error {
	sourceCI := &unstructured.Unstructured{}
	sourceCI.SetGroupVersionKind(ComputeInstanceGVK)
	if source.ComputeInstanceName == "" {
		return fmt.Errorf("backup status must include source ComputeInstance name")
	}
	if source.Image != "" && source.Size != "" && source.SSHUsername != "" && source.SSHPublicKeySecretName != "" {
		return nil
	}
	if err := r.Get(ctx, types.NamespacedName{Namespace: namespace, Name: source.ComputeInstanceName}, sourceCI); err != nil {
		return fmt.Errorf("backup sourceSpec is incomplete and live ComputeInstance/%s was not found", source.ComputeInstanceName)
	}
	if source.Image == "" {
		source.Image, _, _ = unstructured.NestedString(sourceCI.Object, "spec", "image")
	}
	if source.Size == "" {
		source.Size, _, _ = unstructured.NestedString(sourceCI.Object, "spec", "size")
	}
	if source.SSHUsername == "" {
		source.SSHUsername, _, _ = unstructured.NestedString(sourceCI.Object, "spec", "access", "ssh", "username")
	}
	if source.SSHPublicKeySecretName == "" {
		source.SSHPublicKeySecretName, _, _ = unstructured.NestedString(sourceCI.Object, "spec", "access", "ssh", "publicKeySecretRef", "name")
	}
	if source.Image == "" {
		source.Image = "debian-12"
	}
	if source.Size == "" {
		source.Size = "small"
	}
	if source.SSHUsername == "" || source.SSHPublicKeySecretName == "" {
		return fmt.Errorf("backup status must include sourceSpec SSH username and public key Secret name")
	}
	return nil
}

func (r *Reconciler) verifyCompletedRestore(ctx context.Context, restore *unstructured.Unstructured, spec RestoreSpec, source SourceSpec, jobSpec RunnerJobSpec) error {
	veleroRestore := &unstructured.Unstructured{}
	veleroRestore.SetGroupVersionKind(VeleroRestoreGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: VeleroNamespace, Name: jobSpec.VeleroRestoreName}, veleroRestore); err != nil {
		return r.setStatus(ctx, restore, "RestoringPVC", "RestoringPVC", fmt.Sprintf("Waiting for Velero Restore/%s", jobSpec.VeleroRestoreName), nil)
	}
	restorePhase, _, _ := unstructured.NestedString(veleroRestore.Object, "status", "phase")
	if restorePhase == "Failed" || restorePhase == "PartiallyFailed" {
		return r.setStatus(ctx, restore, "Failed", "VeleroRestoreFailed", fmt.Sprintf("Velero Restore/%s phase is %s", jobSpec.VeleroRestoreName, restorePhase), nil)
	}
	if restorePhase != "Completed" {
		return r.setStatus(ctx, restore, "RestoringPVC", "RestoringPVC", fmt.Sprintf("Velero Restore/%s phase is %s", jobSpec.VeleroRestoreName, valueOrMissing(restorePhase)), nil)
	}

	targetCI := &unstructured.Unstructured{}
	targetCI.SetGroupVersionKind(ComputeInstanceGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.TargetNamespace, Name: spec.TargetName}, targetCI); err != nil {
		return r.setStatus(ctx, restore, "Failed", "TargetComputeInstanceNotFound", fmt.Sprintf("ComputeInstance/%s does not exist", spec.TargetName), nil)
	}
	targetRootPVC, _, _ := unstructured.NestedString(targetCI.Object, "spec", "storage", "existingRootPVC")
	if targetRootPVC == "" {
		return r.setStatus(ctx, restore, "Failed", "TargetComputeInstanceNotFound", fmt.Sprintf("ComputeInstance/%s has no existingRootPVC", spec.TargetName), nil)
	}

	pvc := &corev1.PersistentVolumeClaim{}
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.TargetNamespace, Name: targetRootPVC}, pvc); err != nil || pvc.Status.Phase != corev1.ClaimBound {
		return r.setStatus(ctx, restore, "Failed", "RestoredPVCNotBound", fmt.Sprintf("PVC/%s phase is %s", targetRootPVC, valueOrMissing(string(pvc.Status.Phase))), nil)
	}

	vm := &unstructured.Unstructured{}
	vm.SetGroupVersionKind(KubeVirtVMGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.TargetNamespace, Name: spec.TargetName}, vm); err != nil {
		return r.setStatus(ctx, restore, "Failed", "TargetVirtualMachineNotStopped", fmt.Sprintf("VirtualMachine/%s runStrategy is missing", spec.TargetName), nil)
	}
	runStrategy, _, _ := unstructured.NestedString(vm.Object, "spec", "runStrategy")
	if runStrategy != "Halted" {
		return r.setStatus(ctx, restore, "Failed", "TargetVirtualMachineNotStopped", fmt.Sprintf("VirtualMachine/%s runStrategy is %s", spec.TargetName, valueOrMissing(runStrategy)), nil)
	}

	vmi := &unstructured.Unstructured{}
	vmi.SetGroupVersionKind(KubeVirtVMIGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.TargetNamespace, Name: spec.TargetName}, vmi); err == nil {
		return r.setStatus(ctx, restore, "Failed", "TargetVirtualMachineInstanceRunning", fmt.Sprintf("VirtualMachineInstance/%s exists; restored VM must stay stopped", spec.TargetName), nil)
	} else if !apierrors.IsNotFound(err) {
		return err
	}

	extra := statusSourceAndTarget(spec, source, jobSpec)
	target := extra["target"].(map[string]any)
	target["rootPVC"] = targetRootPVC
	extra["completedAt"] = time.Now().UTC().Format(time.RFC3339)
	return r.setStatus(ctx, restore, "Completed", "Completed", fmt.Sprintf("Velero Restore/%s completed and ComputeInstance/%s was created stopped", jobSpec.VeleroRestoreName, spec.TargetName), extra)
}

func statusSourceAndTarget(spec RestoreSpec, source SourceSpec, jobSpec RunnerJobSpec) map[string]any {
	return map[string]any{
		"source": map[string]any{
			"namespace":              spec.Namespace,
			"backupName":             spec.BackupName,
			"veleroBackupName":       source.VeleroBackupName,
			"computeInstanceName":    source.ComputeInstanceName,
			"rootPVC":                source.RootPVC,
			"image":                  source.Image,
			"size":                   source.Size,
			"sshUsername":            source.SSHUsername,
			"sshPublicKeySecretName": source.SSHPublicKeySecretName,
		},
		"target": map[string]any{
			"namespace":           spec.TargetNamespace,
			"computeInstanceName": spec.TargetName,
			"power":               "Stopped",
		},
		"runnerJobName":     jobSpec.RunnerJobName,
		"veleroRestoreName": jobSpec.VeleroRestoreName,
	}
}

func (r *Reconciler) deleteRunnerJob(ctx context.Context, spec RestoreSpec) error {
	name := RunnerJobName(spec.Namespace, spec.Name)
	job := &batchv1.Job{}
	err := r.Get(ctx, types.NamespacedName{Namespace: r.ControllerNamespace, Name: name}, job)
	if apierrors.IsNotFound(err) {
		return nil
	}
	if err != nil {
		return err
	}
	return client.IgnoreNotFound(r.Delete(ctx, job))
}

func (r *Reconciler) setStatus(ctx context.Context, restore *unstructured.Unstructured, phase, reason, message string, extra map[string]any) error {
	status := map[string]any{
		"phase":   phase,
		"reason":  reason,
		"message": message,
		"conditions": []any{
			map[string]any{
				"type":               "Ready",
				"status":             map[bool]string{true: "True", false: "False"}[phase == "Completed"],
				"reason":             reason,
				"message":            message,
				"lastTransitionTime": time.Now().UTC().Format(time.RFC3339),
			},
		},
	}
	if phase == "Validating" || phase == "RestoringPVC" {
		if _, ok := restore.Object["status"]; !ok {
			status["startedAt"] = time.Now().UTC().Format(time.RFC3339)
		}
	}
	for key, value := range extra {
		status[key] = value
	}
	if err := unstructured.SetNestedMap(restore.Object, status, "status"); err != nil {
		return err
	}
	err := r.Status().Update(ctx, restore)
	if apierrors.IsConflict(err) {
		return nil
	}
	return err
}

func (r *Reconciler) SetupWithManager(mgr ctrl.Manager) error {
	restore := &unstructured.Unstructured{}
	restore.SetGroupVersionKind(RestoreGVK)
	return ctrl.NewControllerManagedBy(mgr).
		Named("computeinstancerestore").
		For(restore).
		Complete(r)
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
