package backup

import "testing"

func TestBuildRunnerJob(t *testing.T) {
	job, err := BuildRunnerJob(RunnerJobSpec{
		BackupSpec: BackupSpec{
			Namespace:   "vm-workloads",
			Name:        "daily-test",
			TargetName:  "debian-12-lan",
			Mode:        "StoppedSnapshot",
			PowerPolicy: "AutoStopStart",
			Retention:   "168h",
		},
		VeleroBackupName: "computeinstancebackup-vm-workloads-daily-test",
		RunnerJobName:    "cib-vm-workloads-daily-test",
		RequireStopped:   false,
		RestartAfter:     true,
	}, "", "", "", "")
	if err != nil {
		t.Fatalf("BuildRunnerJob() error = %v", err)
	}

	if job.Name != "cib-vm-workloads-daily-test" {
		t.Fatalf("job name = %q", job.Name)
	}
	if job.Namespace != DefaultControllerNS {
		t.Fatalf("job namespace = %q", job.Namespace)
	}
	container := job.Spec.Template.Spec.Containers[0]
	env := map[string]string{}
	for _, item := range container.Env {
		env[item.Name] = item.Value
	}

	if container.Command[1] != DefaultRunnerScript {
		t.Fatalf("runner script = %q", container.Command[1])
	}
	if env["COMPUTEINSTANCE_BACKUP_NAMESPACE"] != "vm-workloads" {
		t.Fatalf("backup namespace env = %q", env["COMPUTEINSTANCE_BACKUP_NAMESPACE"])
	}
	if env["COMPUTEINSTANCE_BACKUP_NAME"] != "debian-12-lan" {
		t.Fatalf("backup target env = %q", env["COMPUTEINSTANCE_BACKUP_NAME"])
	}
	if env["COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED"] != "false" {
		t.Fatalf("require stopped env = %q", env["COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED"])
	}
	if env["COMPUTEINSTANCE_BACKUP_RESTART_AFTER"] != "true" {
		t.Fatalf("restart after env = %q", env["COMPUTEINSTANCE_BACKUP_RESTART_AFTER"])
	}
}

func TestPowerPolicyBooleans(t *testing.T) {
	tests := []struct {
		name           string
		powerPolicy    string
		requireStopped bool
		restartAfter   bool
	}{
		{name: "require stopped", powerPolicy: "RequireStopped", requireStopped: true, restartAfter: false},
		{name: "auto stop start", powerPolicy: "AutoStopStart", requireStopped: false, restartAfter: true},
		{name: "snapshot only", powerPolicy: "SnapshotOnly", requireStopped: false, restartAfter: false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			requireStopped, restartAfter := PowerPolicyBooleans(tt.powerPolicy)
			if requireStopped != tt.requireStopped || restartAfter != tt.restartAfter {
				t.Fatalf("PowerPolicyBooleans(%q) = %t, %t", tt.powerPolicy, requireStopped, restartAfter)
			}
		})
	}
}

func TestMatchesWatchLabelSelector(t *testing.T) {
	labels := map[string]string{
		"platform.kanadome.com/controller-runtime-candidate": "true",
	}

	if !matchesWatchLabelSelector(labels, "platform.kanadome.com/controller-runtime-candidate=true") {
		t.Fatal("expected selector to match")
	}
	if matchesWatchLabelSelector(labels, "platform.kanadome.com/controller-runtime-candidate=false") {
		t.Fatal("expected selector not to match")
	}
	if !matchesWatchLabelSelector(nil, "") {
		t.Fatal("empty selector should match all objects")
	}
}
