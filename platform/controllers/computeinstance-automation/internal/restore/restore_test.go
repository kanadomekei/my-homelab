package restore

import (
	"strings"
	"testing"
)

func TestRestoreNameMatchesShellControllerContract(t *testing.T) {
	got := RestoreName("vm-workloads", "restore-smoke-20260609183625")
	want := "computeinstancerestore-vm-workloads-restore-smoke-2026060918362"
	if got != want {
		t.Fatalf("RestoreName() = %q, want %q", got, want)
	}
}

func TestRunnerJobNameMatchesShellControllerContract(t *testing.T) {
	got := RunnerJobName("vm-workloads", "restore-smoke-20260609183625")
	want := "cir-vm-workloads-restore-smoke-20260609183625"
	if got != want {
		t.Fatalf("RunnerJobName() = %q, want %q", got, want)
	}
}

func TestBuildRunnerJob(t *testing.T) {
	job, err := BuildRunnerJob(validRunnerJobSpec(), "", "", "", "")
	if err != nil {
		t.Fatalf("BuildRunnerJob() returned error: %v", err)
	}

	if job.Name != "cir-vm-workloads-restore-smoke" {
		t.Fatalf("Job name = %q", job.Name)
	}
	if job.Namespace != DefaultControllerNS {
		t.Fatalf("Job namespace = %q", job.Namespace)
	}
	if job.Spec.BackoffLimit == nil || *job.Spec.BackoffLimit != 0 {
		t.Fatalf("BackoffLimit = %v", job.Spec.BackoffLimit)
	}
	pod := job.Spec.Template.Spec
	if pod.ServiceAccountName != DefaultRunnerServiceAcct {
		t.Fatalf("service account = %q", pod.ServiceAccountName)
	}
	if pod.SecurityContext == nil || pod.SecurityContext.RunAsNonRoot == nil || !*pod.SecurityContext.RunAsNonRoot {
		t.Fatalf("pod security context does not require non-root")
	}
	if len(pod.Volumes) != 2 {
		t.Fatalf("volume count = %d", len(pod.Volumes))
	}

	container := pod.Containers[0]
	if container.Name != "restore" {
		t.Fatalf("container name = %q", container.Name)
	}
	if strings.Join(container.Command, " ") != "/bin/bash /opt/computeinstance-backup/computeinstance-restore.sh" {
		t.Fatalf("command = %v", container.Command)
	}
	env := map[string]string{}
	for _, entry := range container.Env {
		env[entry.Name] = entry.Value
	}
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_SOURCE_NAMESPACE", "vm-workloads")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_BACKUP_REQUEST_NAME", "backup-request")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_BACKUP_NAME", "velero-backup")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_SOURCE_NAME", "debian-12-lan")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_SOURCE_ROOT_PVC", "debian-12-lan-root")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_SOURCE_IMAGE", "debian-12")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_SOURCE_SIZE", "small")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_SOURCE_SSH_USERNAME", "kanadome")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_SOURCE_SSH_SECRET", "kanadome-ssh-public-key")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_NAMESPACE", "vm-workloads-restore")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_NAME", "debian-12-lan-restore")
	assertEnv(t, env, "COMPUTEINSTANCE_RESTORE_RESTORE_NAME", "velero-restore")
}

func TestBuildRunnerJobRejectsUnsafeTargetNamespace(t *testing.T) {
	spec := validRunnerJobSpec()
	spec.TargetNamespace = spec.Namespace
	if _, err := BuildRunnerJob(spec, "", "", "", ""); err == nil {
		t.Fatal("BuildRunnerJob() returned nil error for same namespace restore")
	}
}

func TestBuildRunnerJobRejectsRunningTargetPower(t *testing.T) {
	spec := validRunnerJobSpec()
	spec.TargetPower = "Running"
	if _, err := BuildRunnerJob(spec, "", "", "", ""); err == nil {
		t.Fatal("BuildRunnerJob() returned nil error for Running restore")
	}
}

func TestBuildRunnerJobRejectsLANExposure(t *testing.T) {
	spec := validRunnerJobSpec()
	spec.TargetLAN = true
	if _, err := BuildRunnerJob(spec, "", "", "", ""); err == nil {
		t.Fatal("BuildRunnerJob() returned nil error for LAN exposed restore")
	}
}

func TestBuildRunnerJobRequiresRestoreSourceSpec(t *testing.T) {
	spec := validRunnerJobSpec()
	spec.SSHPublicKeySecretName = ""
	if _, err := BuildRunnerJob(spec, "", "", "", ""); err == nil {
		t.Fatal("BuildRunnerJob() returned nil error without source SSH Secret")
	}
}

func TestMatchesWatchLabelSelector(t *testing.T) {
	labels := map[string]string{
		"platform.kanadome.com/controller-runtime-candidate": "true",
	}
	if !matchesWatchLabelSelector(labels, "platform.kanadome.com/controller-runtime-candidate=true") {
		t.Fatal("selector did not match candidate label")
	}
	if matchesWatchLabelSelector(labels, "platform.kanadome.com/controller-runtime-candidate=false") {
		t.Fatal("selector matched the wrong label value")
	}
	if !matchesWatchLabelSelector(labels, "") {
		t.Fatal("empty selector should match")
	}
	if matchesWatchLabelSelector(labels, "not a selector") {
		t.Fatal("invalid selector should not match")
	}
}

func validRunnerJobSpec() RunnerJobSpec {
	return RunnerJobSpec{
		RestoreSpec: RestoreSpec{
			Namespace:       "vm-workloads",
			Name:            "restore-smoke",
			BackupName:      "backup-request",
			TargetNamespace: "vm-workloads-restore",
			TargetName:      "debian-12-lan-restore",
			TargetPower:     "Stopped",
			TargetLAN:       false,
		},
		SourceSpec: SourceSpec{
			VeleroBackupName:       "velero-backup",
			ComputeInstanceName:    "debian-12-lan",
			ComputeInstanceUID:     "source-uid",
			RootPVC:                "debian-12-lan-root",
			Image:                  "debian-12",
			Size:                   "small",
			SSHUsername:            "kanadome",
			SSHPublicKeySecretName: "kanadome-ssh-public-key",
		},
		VeleroRestoreName: "velero-restore",
		RunnerJobName:     "cir-vm-workloads-restore-smoke",
	}
}

func assertEnv(t *testing.T, env map[string]string, name, want string) {
	t.Helper()
	if env[name] != want {
		t.Fatalf("%s = %q, want %q", name, env[name], want)
	}
}
