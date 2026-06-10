package branch

import (
	"testing"
	"time"

	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/types"
)

func testBranch() *unstructured.Unstructured {
	obj := &unstructured.Unstructured{}
	obj.SetGroupVersionKind(DatabaseBranchGVK)
	obj.SetNamespace("app-dev")
	obj.SetName("app-pr-123")
	obj.SetUID(types.UID("test-uid"))
	obj.Object["spec"] = map[string]any{
		"sourceRef": map[string]any{"name": "app-main"},
		"mode":      "SchemaOnly",
		"ttl":       "72h",
		"database": map[string]any{
			"name":  "app",
			"owner": "app",
		},
	}
	return obj
}

func testSourceDatabaseInstance(engine string) *unstructured.Unstructured {
	obj := &unstructured.Unstructured{}
	obj.SetGroupVersionKind(DatabaseInstanceGVK)
	obj.SetNamespace("app-dev")
	obj.SetName("app-main")
	obj.Object["spec"] = map[string]any{
		"engine": engine,
	}
	return obj
}

func testSourceDatabaseInstanceWithRuntime(engine, runtime string) *unstructured.Unstructured {
	obj := testSourceDatabaseInstance(engine)
	_ = unstructured.SetNestedField(obj.Object, runtime, "spec", "runtime")
	return obj
}

func TestSpecFromUnstructured(t *testing.T) {
	spec, err := SpecFromUnstructured(testBranch())
	if err != nil {
		t.Fatal(err)
	}
	if spec.Namespace != "app-dev" || spec.Name != "app-pr-123" {
		t.Fatalf("unexpected identity: %#v", spec)
	}
	if spec.SourceName != "app-main" {
		t.Fatalf("unexpected source: %s", spec.SourceName)
	}
	if spec.Mode != "SchemaOnly" {
		t.Fatalf("unexpected mode: %s", spec.Mode)
	}
	if spec.TTL != 72*time.Hour {
		t.Fatalf("unexpected ttl: %s", spec.TTL)
	}
	if spec.DatabaseName != "app" || spec.Owner != "app" {
		t.Fatalf("unexpected database fields: %#v", spec)
	}
}

func TestSpecFromUnstructuredRejectsInvalidTTL(t *testing.T) {
	obj := testBranch()
	_ = unstructured.SetNestedField(obj.Object, "999h", "spec", "ttl")
	if _, err := SpecFromUnstructured(obj); err == nil {
		t.Fatal("expected invalid ttl error")
	}
}

func TestSpecFromUnstructuredAcceptsShortPreviewTTL(t *testing.T) {
	obj := testBranch()
	_ = unstructured.SetNestedField(obj.Object, "2m", "spec", "ttl")
	spec, err := SpecFromUnstructured(obj)
	if err != nil {
		t.Fatal(err)
	}
	if spec.TTL != 2*time.Minute {
		t.Fatalf("unexpected ttl: %s", spec.TTL)
	}
}

func TestBuildCluster(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	cluster := BuildCluster(spec, branch)
	if cluster.GetName() != "app-pr-123-pg" {
		t.Fatalf("unexpected cluster name: %s", cluster.GetName())
	}
	if got := cluster.GetLabels()[BranchNameLabel]; got != "app-pr-123" {
		t.Fatalf("missing branch label: %s", got)
	}
	if got := cluster.GetLabels()[RuntimeLabel]; got != RuntimePostgresCloudNativePG {
		t.Fatalf("missing runtime label: %s", got)
	}
	storageSize, _, _ := unstructured.NestedString(cluster.Object, "spec", "storage", "size")
	if storageSize != "1Gi" {
		t.Fatalf("unexpected storage size: %s", storageSize)
	}
	database, _, _ := unstructured.NestedString(cluster.Object, "spec", "bootstrap", "initdb", "database")
	if database != "app" {
		t.Fatalf("unexpected database: %s", database)
	}
}

func TestRuntimeAdapterForSourceDefaultsPostgresToCloudNativePG(t *testing.T) {
	adapter, err := RuntimeAdapterForSource(testSourceDatabaseInstance("postgres"))
	if err != nil {
		t.Fatal(err)
	}
	if adapter.ID() != RuntimePostgresCloudNativePG {
		t.Fatalf("unexpected runtime adapter: %s", adapter.ID())
	}
	if adapter.Engine() != EnginePostgres {
		t.Fatalf("unexpected runtime engine: %s", adapter.Engine())
	}
}

func TestRuntimeAdapterForSourceDefaultsMySQLToUnsupportedPerconaBranchRuntime(t *testing.T) {
	if _, err := RuntimeAdapterForSource(testSourceDatabaseInstance("mysql")); err == nil {
		t.Fatal("expected unsupported mysql branch runtime error")
	}
}

func TestRuntimeAdapterForSourceRejectsExplicitMySQLPerconaBranchRuntime(t *testing.T) {
	if _, err := RuntimeAdapterForSource(testSourceDatabaseInstanceWithRuntime("mysql", RuntimeMySQLPercona)); err == nil {
		t.Fatal("expected unsupported mysql branch runtime error")
	}
}

func TestRuntimeAdapterForSourceRejectsUnknownEngine(t *testing.T) {
	if _, err := RuntimeAdapterForSource(testSourceDatabaseInstance("sqlite")); err == nil {
		t.Fatal("expected unsupported engine error")
	}
}

func TestPostgresCloudNativePGStatusFields(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	fields := PostgresCloudNativePGRuntime{}.StatusFields(spec)
	if fields["clusterName"] != "app-pr-123-pg" {
		t.Fatalf("unexpected clusterName: %v", fields["clusterName"])
	}
	if fields["rwServiceName"] != "app-pr-123-pg-rw" {
		t.Fatalf("unexpected rwServiceName: %v", fields["rwServiceName"])
	}
	if fields["connectionSecretName"] != "app-pr-123-pg-app" {
		t.Fatalf("unexpected connectionSecretName: %v", fields["connectionSecretName"])
	}
	if fields["schemaCopyJobName"] != "app-pr-123-schema-copy" {
		t.Fatalf("unexpected schemaCopyJobName: %v", fields["schemaCopyJobName"])
	}
}

func TestBuildSchemaCopyJob(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	job := BuildSchemaCopyJob(spec, "app-main-app", branch)
	if job.Name != "app-pr-123-schema-copy" {
		t.Fatalf("unexpected job name: %s", job.Name)
	}
	container := job.Spec.Template.Spec.Containers[0]
	if container.Image != DefaultImage {
		t.Fatalf("unexpected image: %s", container.Image)
	}
	if len(container.Env) != 2 {
		t.Fatalf("expected source and target env vars, got %d", len(container.Env))
	}
	if container.Env[0].ValueFrom.SecretKeyRef.Name != "app-main-app" {
		t.Fatalf("unexpected source secret: %s", container.Env[0].ValueFrom.SecretKeyRef.Name)
	}
	if container.Env[1].ValueFrom.SecretKeyRef.Name != "app-pr-123-pg-app" {
		t.Fatalf("unexpected target secret: %s", container.Env[1].ValueFrom.SecretKeyRef.Name)
	}
}
