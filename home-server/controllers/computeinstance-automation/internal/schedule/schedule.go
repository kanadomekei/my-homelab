package schedule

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
	BackupScheduleKind       = "ComputeInstanceBackupSchedule"
	ComputeInstanceKind      = "ComputeInstance"
	Finalizer                = "platform.kanadome.com/computeinstance-backup-schedule"
	DefaultControllerNS      = "computeinstance-automation"
	DefaultRunnerServiceAcct = "computeinstance-backup"
	DefaultRunnerImage       = "alpine/k8s:1.34.1"
	DefaultRunnerScript      = "/opt/computeinstance-backup/computeinstance-backup-schedule-runner.sh"
	DefaultTimeZone          = "Asia/Tokyo"
	ConfigMapName            = "computeinstance-backup-scripts"
	ScheduleNameLabel        = "platform.kanadome.com/computeinstance-backup-schedule"
	ScheduleNamespaceLabel   = "platform.kanadome.com/computeinstance-backup-schedule-namespace"
	ComputeInstanceLabel     = "platform.kanadome.com/computeinstance"
	AppPartOfLabel           = "computeinstance-backup-automation"
	AppNameLabel             = "computeinstance-backup-schedule"
)

var (
	BackupScheduleGVK = schema.GroupVersionKind{
		Group:   Group,
		Version: Version,
		Kind:    BackupScheduleKind,
	}
	ComputeInstanceGVK = schema.GroupVersionKind{
		Group:   Group,
		Version: Version,
		Kind:    ComputeInstanceKind,
	}
)

type ScheduleSpec struct {
	Namespace   string
	Name        string
	TargetName  string
	Schedule    string
	Mode        string
	PowerPolicy string
	Retention   string
	Suspend     bool
}

type Reconciler struct {
	client.Client
	Scheme              *runtime.Scheme
	ControllerNamespace string
	RunnerServiceAcct   string
	RunnerImage         string
	RunnerScript        string
	TimeZone            string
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
	if r.TimeZone == "" {
		r.TimeZone = DefaultTimeZone
	}
}

func CronForSchedule(schedule string) (string, error) {
	switch schedule {
	case "daily":
		return "10 18 * * *", nil
	case "weekly":
		return "10 19 * * 0", nil
	case "monthly":
		return "10 20 1 * *", nil
	default:
		return "", fmt.Errorf("unsupported schedule %q", schedule)
	}
}

func CronJobName(namespace, name string) string {
	raw := sanitizeDNSLabel(fmt.Sprintf("cibs-%s-%s", namespace, name))
	if len(raw) > 52 {
		raw = strings.TrimRight(raw[:52], "-")
	}
	return raw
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

func BuildCronJob(spec ScheduleSpec, controllerNamespace, serviceAccount, image, script, timeZone string) (*batchv1.CronJob, error) {
	cron, err := CronForSchedule(spec.Schedule)
	if err != nil {
		return nil, err
	}
	if spec.TargetName == "" {
		return nil, fmt.Errorf("target name is required")
	}
	if spec.Mode == "" {
		spec.Mode = "StoppedSnapshot"
	}
	if spec.Mode != "StoppedSnapshot" && spec.Mode != "OnlineSnapshot" {
		return nil, fmt.Errorf("unsupported mode %q", spec.Mode)
	}
	if spec.PowerPolicy != "RequireStopped" && spec.PowerPolicy != "AutoStopStart" && spec.PowerPolicy != "SnapshotOnly" {
		return nil, fmt.Errorf("unsupported power policy %q", spec.PowerPolicy)
	}
	if spec.Mode == "OnlineSnapshot" && spec.PowerPolicy != "SnapshotOnly" {
		return nil, fmt.Errorf("OnlineSnapshot requires SnapshotOnly")
	}
	if spec.Mode == "StoppedSnapshot" && spec.PowerPolicy == "SnapshotOnly" {
		return nil, fmt.Errorf("SnapshotOnly requires OnlineSnapshot")
	}
	if spec.Retention == "" {
		spec.Retention = "168h"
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
	if timeZone == "" {
		timeZone = DefaultTimeZone
	}

	name := CronJobName(spec.Namespace, spec.Name)
	labels := map[string]string{
		"app.kubernetes.io/name":    AppNameLabel,
		"app.kubernetes.io/part-of": AppPartOfLabel,
		ScheduleNameLabel:           spec.Name,
		ScheduleNamespaceLabel:      spec.Namespace,
		ComputeInstanceLabel:        spec.TargetName,
	}
	nonRoot := true
	user := int64(1001)
	fsGroup := int64(1001)
	allowPrivilegeEscalation := false
	readOnlyRootFilesystem := true

	return &batchv1.CronJob{
		ObjectMeta: metav1.ObjectMeta{
			Name:      name,
			Namespace: controllerNamespace,
			Labels:    labels,
		},
		Spec: batchv1.CronJobSpec{
			Schedule:                   cron,
			TimeZone:                   &timeZone,
			Suspend:                    &spec.Suspend,
			ConcurrencyPolicy:          batchv1.ForbidConcurrent,
			StartingDeadlineSeconds:    ptr(int64(900)),
			SuccessfulJobsHistoryLimit: ptr(int32(3)),
			FailedJobsHistoryLimit:     ptr(int32(3)),
			JobTemplate: batchv1.JobTemplateSpec{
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
									Name:            "schedule",
									Image:           image,
									ImagePullPolicy: corev1.PullIfNotPresent,
									Command:         []string{"/bin/bash", script},
									Env: []corev1.EnvVar{
										{Name: "HOME", Value: "/tmp"},
										{Name: "COMPUTEINSTANCE_BACKUP_SCHEDULE_NAMESPACE", Value: spec.Namespace},
										{Name: "COMPUTEINSTANCE_BACKUP_SCHEDULE_NAME", Value: spec.Name},
										{Name: "COMPUTEINSTANCE_BACKUP_SCHEDULE_TARGET", Value: spec.TargetName},
										{Name: "COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE", Value: spec.Mode},
										{Name: "COMPUTEINSTANCE_BACKUP_SCHEDULE_POWER_POLICY", Value: spec.PowerPolicy},
										{Name: "COMPUTEINSTANCE_BACKUP_SCHEDULE_RETENTION", Value: spec.Retention},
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
			},
		},
	}, nil
}

func (r *Reconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	r.defaults()

	schedule := &unstructured.Unstructured{}
	schedule.SetGroupVersionKind(BackupScheduleGVK)
	if err := r.Get(ctx, req.NamespacedName, schedule); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}
	if !matchesWatchLabelSelector(schedule.GetLabels(), r.WatchLabelSelector) {
		return ctrl.Result{}, nil
	}

	spec := ScheduleSpecFromUnstructured(schedule)
	if !schedule.GetDeletionTimestamp().IsZero() {
		if err := r.deleteCronJob(ctx, spec); err != nil {
			return ctrl.Result{}, err
		}
		if controllerutil.ContainsFinalizer(schedule, Finalizer) {
			controllerutil.RemoveFinalizer(schedule, Finalizer)
			err := r.Update(ctx, schedule)
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
		return ctrl.Result{}, nil
	}

	if !controllerutil.ContainsFinalizer(schedule, Finalizer) {
		controllerutil.AddFinalizer(schedule, Finalizer)
		if err := r.Update(ctx, schedule); err != nil {
			if apierrors.IsConflict(err) {
				return ctrl.Result{}, nil
			}
			return ctrl.Result{}, err
		}
		return ctrl.Result{Requeue: true}, nil
	}

	target := &unstructured.Unstructured{}
	target.SetGroupVersionKind(ComputeInstanceGVK)
	if err := r.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: spec.TargetName}, target); err != nil {
		return ctrl.Result{}, r.setStatus(ctx, schedule, "Failed", "TargetNotFound", fmt.Sprintf("ComputeInstance/%s was not found", spec.TargetName), "", "")
	}

	cronJob, err := BuildCronJob(spec, r.ControllerNamespace, r.RunnerServiceAcct, r.RunnerImage, r.RunnerScript, r.TimeZone)
	if err != nil {
		return ctrl.Result{}, r.setStatus(ctx, schedule, "Failed", "InvalidSpec", err.Error(), "", "")
	}
	current := &batchv1.CronJob{}
	err = r.Get(ctx, types.NamespacedName{Namespace: cronJob.Namespace, Name: cronJob.Name}, current)
	if apierrors.IsNotFound(err) {
		if err := r.Create(ctx, cronJob); err != nil {
			return ctrl.Result{}, err
		}
	} else if err != nil {
		return ctrl.Result{}, err
	} else {
		current.Labels = cronJob.Labels
		current.Spec = cronJob.Spec
		if err := r.Update(ctx, current); err != nil {
			return ctrl.Result{}, err
		}
	}

	return ctrl.Result{RequeueAfter: 10 * time.Minute}, r.setStatus(ctx, schedule, "Ready", "Ready", fmt.Sprintf("CronJob/%s is reconciled", cronJob.Name), cronJob.Name, cronJob.Spec.Schedule)
}

func ScheduleSpecFromUnstructured(obj *unstructured.Unstructured) ScheduleSpec {
	retention, _, _ := unstructured.NestedString(obj.Object, "spec", "retention")
	suspend, _, _ := unstructured.NestedBool(obj.Object, "spec", "suspend")
	targetName, _, _ := unstructured.NestedString(obj.Object, "spec", "targetRef", "name")
	schedule, _, _ := unstructured.NestedString(obj.Object, "spec", "schedule")
	mode, _, _ := unstructured.NestedString(obj.Object, "spec", "mode")
	powerPolicy, _, _ := unstructured.NestedString(obj.Object, "spec", "powerPolicy")
	return ScheduleSpec{
		Namespace:   obj.GetNamespace(),
		Name:        obj.GetName(),
		TargetName:  targetName,
		Schedule:    schedule,
		Mode:        mode,
		PowerPolicy: powerPolicy,
		Retention:   retention,
		Suspend:     suspend,
	}
}

func (r *Reconciler) deleteCronJob(ctx context.Context, spec ScheduleSpec) error {
	name := CronJobName(spec.Namespace, spec.Name)
	cronJob := &batchv1.CronJob{}
	err := r.Get(ctx, types.NamespacedName{Namespace: r.ControllerNamespace, Name: name}, cronJob)
	if apierrors.IsNotFound(err) {
		return nil
	}
	if err != nil {
		return err
	}
	return client.IgnoreNotFound(r.Delete(ctx, cronJob))
}

func (r *Reconciler) setStatus(ctx context.Context, schedule *unstructured.Unstructured, phase, reason, message, cronJobName, cron string) error {
	status := map[string]any{
		"phase":   phase,
		"reason":  reason,
		"message": message,
		"conditions": []any{
			map[string]any{
				"type":               "Ready",
				"status":             map[bool]string{true: "True", false: "False"}[phase == "Ready"],
				"reason":             reason,
				"message":            message,
				"lastTransitionTime": time.Now().UTC().Format(time.RFC3339),
			},
		},
	}
	if cronJobName != "" {
		status["cronJobName"] = cronJobName
	}
	if cron != "" {
		status["cron"] = cron
		status["timeZone"] = r.TimeZone
	}
	if err := unstructured.SetNestedMap(schedule.Object, status, "status"); err != nil {
		return err
	}
	err := r.Status().Update(ctx, schedule)
	if apierrors.IsConflict(err) {
		return nil
	}
	return err
}

func (r *Reconciler) SetupWithManager(mgr ctrl.Manager) error {
	schedule := &unstructured.Unstructured{}
	schedule.SetGroupVersionKind(BackupScheduleGVK)
	return ctrl.NewControllerManagedBy(mgr).
		Named("computeinstancebackupschedule").
		For(schedule).
		Complete(r)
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

func ptr[T any](value T) *T {
	return &value
}
