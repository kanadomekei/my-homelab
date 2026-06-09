package schedule

import (
	"testing"
)

func TestCronForSchedule(t *testing.T) {
	tests := map[string]string{
		"daily":   "10 18 * * *",
		"weekly":  "10 19 * * 0",
		"monthly": "10 20 1 * *",
	}

	for schedule, want := range tests {
		got, err := CronForSchedule(schedule)
		if err != nil {
			t.Fatalf("CronForSchedule(%q) returned error: %v", schedule, err)
		}
		if got != want {
			t.Fatalf("CronForSchedule(%q) = %q, want %q", schedule, got, want)
		}
	}
}

func TestCronForScheduleRejectsUnknownCadence(t *testing.T) {
	if _, err := CronForSchedule("hourly"); err == nil {
		t.Fatal("CronForSchedule(\"hourly\") returned nil error")
	}
}

func TestCronJobNameMatchesShellControllerContract(t *testing.T) {
	got := CronJobName("vm-workloads", "schedule-smoke-weekly")
	want := "cibs-vm-workloads-schedule-smoke-weekly"
	if got != want {
		t.Fatalf("CronJobName() = %q, want %q", got, want)
	}
}

func TestCronJobNameIsDNSLabelAndBounded(t *testing.T) {
	got := CronJobName("VM_Workloads", "A_Very_Long_Schedule_Name_With_Unsupported_Characters_And_Length")
	if len(got) > 52 {
		t.Fatalf("CronJobName() length = %d, want <= 52", len(got))
	}
	for _, r := range got {
		valid := (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '-'
		if !valid {
			t.Fatalf("CronJobName() contains invalid rune %q in %q", r, got)
		}
	}
}

func TestBuildCronJob(t *testing.T) {
	cronJob, err := BuildCronJob(ScheduleSpec{
		Namespace:   "vm-workloads",
		Name:        "debian-weekly",
		TargetName:  "debian-12-lan",
		Schedule:    "weekly",
		Mode:        "OnlineSnapshot",
		PowerPolicy: "SnapshotOnly",
		Retention:   "672h",
		Suspend:     true,
	}, "", "", "", "", "")
	if err != nil {
		t.Fatalf("BuildCronJob() returned error: %v", err)
	}

	if cronJob.Name != "cibs-vm-workloads-debian-weekly" {
		t.Fatalf("CronJob name = %q", cronJob.Name)
	}
	if cronJob.Namespace != DefaultControllerNS {
		t.Fatalf("CronJob namespace = %q", cronJob.Namespace)
	}
	if cronJob.Spec.Schedule != "10 19 * * 0" {
		t.Fatalf("CronJob schedule = %q", cronJob.Spec.Schedule)
	}
	if cronJob.Spec.TimeZone == nil || *cronJob.Spec.TimeZone != DefaultTimeZone {
		t.Fatalf("CronJob timezone = %v", cronJob.Spec.TimeZone)
	}
	if cronJob.Spec.Suspend == nil || !*cronJob.Spec.Suspend {
		t.Fatalf("CronJob suspend = %v", cronJob.Spec.Suspend)
	}

	container := cronJob.Spec.JobTemplate.Spec.Template.Spec.Containers[0]
	env := map[string]string{}
	for _, entry := range container.Env {
		env[entry.Name] = entry.Value
	}
	if env["COMPUTEINSTANCE_BACKUP_SCHEDULE_NAMESPACE"] != "vm-workloads" {
		t.Fatalf("namespace env = %q", env["COMPUTEINSTANCE_BACKUP_SCHEDULE_NAMESPACE"])
	}
	if env["COMPUTEINSTANCE_BACKUP_SCHEDULE_TARGET"] != "debian-12-lan" {
		t.Fatalf("target env = %q", env["COMPUTEINSTANCE_BACKUP_SCHEDULE_TARGET"])
	}
	if env["COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE"] != "OnlineSnapshot" {
		t.Fatalf("mode env = %q", env["COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE"])
	}
	if env["COMPUTEINSTANCE_BACKUP_SCHEDULE_POWER_POLICY"] != "SnapshotOnly" {
		t.Fatalf("power policy env = %q", env["COMPUTEINSTANCE_BACKUP_SCHEDULE_POWER_POLICY"])
	}
	if env["COMPUTEINSTANCE_BACKUP_SCHEDULE_RETENTION"] != "672h" {
		t.Fatalf("retention env = %q", env["COMPUTEINSTANCE_BACKUP_SCHEDULE_RETENTION"])
	}
}

func TestBuildCronJobDefaultsModeToStoppedSnapshot(t *testing.T) {
	cronJob, err := BuildCronJob(ScheduleSpec{
		Namespace:   "vm-workloads",
		Name:        "debian-weekly",
		TargetName:  "debian-12-lan",
		Schedule:    "weekly",
		PowerPolicy: "AutoStopStart",
		Retention:   "672h",
		Suspend:     true,
	}, "", "", "", "", "")
	if err != nil {
		t.Fatalf("BuildCronJob() returned error: %v", err)
	}

	container := cronJob.Spec.JobTemplate.Spec.Template.Spec.Containers[0]
	env := map[string]string{}
	for _, entry := range container.Env {
		env[entry.Name] = entry.Value
	}
	if env["COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE"] != "StoppedSnapshot" {
		t.Fatalf("mode env = %q", env["COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE"])
	}
}

func TestBuildCronJobRejectsInvalidPowerPolicy(t *testing.T) {
	_, err := BuildCronJob(ScheduleSpec{
		Namespace:   "vm-workloads",
		Name:        "bad",
		TargetName:  "debian-12-lan",
		Schedule:    "weekly",
		PowerPolicy: "SnapshotOnly",
	}, "", "", "", "", "")
	if err == nil {
		t.Fatal("BuildCronJob() returned nil error for invalid power policy")
	}
}

func TestBuildCronJobRejectsMismatchedOnlineMode(t *testing.T) {
	_, err := BuildCronJob(ScheduleSpec{
		Namespace:   "vm-workloads",
		Name:        "bad",
		TargetName:  "debian-12-lan",
		Schedule:    "weekly",
		Mode:        "OnlineSnapshot",
		PowerPolicy: "AutoStopStart",
	}, "", "", "", "", "")
	if err == nil {
		t.Fatal("BuildCronJob() returned nil error for mismatched online mode")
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
