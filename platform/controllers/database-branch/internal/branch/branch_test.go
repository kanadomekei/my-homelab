package branch

import (
	"strings"
	"testing"
	"time"

	corev1 "k8s.io/api/core/v1"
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

func TestRuntimeAdapterForSourceDefaultsMySQLToPercona(t *testing.T) {
	adapter, err := RuntimeAdapterForSource(testSourceDatabaseInstance("mysql"))
	if err != nil {
		t.Fatal(err)
	}
	if adapter.ID() != RuntimeMySQLPercona {
		t.Fatalf("unexpected runtime adapter: %s", adapter.ID())
	}
	if adapter.Engine() != EngineMySQL {
		t.Fatalf("unexpected runtime engine: %s", adapter.Engine())
	}
}

func TestRuntimeAdapterForSourceAcceptsExplicitMySQLPercona(t *testing.T) {
	adapter, err := RuntimeAdapterForSource(testSourceDatabaseInstanceWithRuntime("mysql", RuntimeMySQLPercona))
	if err != nil {
		t.Fatal(err)
	}
	if adapter.ID() != RuntimeMySQLPercona {
		t.Fatalf("unexpected runtime adapter: %s", adapter.ID())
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

func TestStatusForIncludesEngineAndRuntime(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	status := statusFor(MySQLPerconaRuntime{}, spec, "Ready", "SchemaCopied", "branch database is ready")
	if status["engine"] != EngineMySQL {
		t.Fatalf("unexpected engine: %v", status["engine"])
	}
	if status["runtime"] != RuntimeMySQLPercona {
		t.Fatalf("unexpected runtime: %v", status["runtime"])
	}
}

func TestMySQLPerconaStatusFields(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	fields := MySQLPerconaRuntime{}.StatusFields(spec)
	if fields["clusterName"] != "app-pr-123-mysql" {
		t.Fatalf("unexpected clusterName: %v", fields["clusterName"])
	}
	if fields["rwServiceName"] != "app-pr-123-mysql-haproxy" {
		t.Fatalf("unexpected rwServiceName: %v", fields["rwServiceName"])
	}
	if fields["connectionSecretName"] != "app-pr-123-mysql-app" {
		t.Fatalf("unexpected connectionSecretName: %v", fields["connectionSecretName"])
	}
	if fields["schemaCopyJobName"] != "app-pr-123-schema-copy" {
		t.Fatalf("unexpected schemaCopyJobName: %v", fields["schemaCopyJobName"])
	}
}

func TestBuildMySQLPerconaCluster(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	cluster := MySQLPerconaRuntime{}.BuildCluster(spec, branch)
	if cluster.GetName() != "app-pr-123-mysql" {
		t.Fatalf("unexpected cluster name: %s", cluster.GetName())
	}
	if cluster.GroupVersionKind() != PerconaServerMySQLGVK {
		t.Fatalf("unexpected gvk: %s", cluster.GroupVersionKind())
	}
	if got := cluster.GetLabels()[RuntimeLabel]; got != RuntimeMySQLPercona {
		t.Fatalf("missing runtime label: %s", got)
	}
	secretsName, _, _ := unstructured.NestedString(cluster.Object, "spec", "secretsName")
	if secretsName != "app-pr-123-mysql-secrets" {
		t.Fatalf("unexpected secretsName: %s", secretsName)
	}
	mysqlSize, _, _ := unstructured.NestedBool(cluster.Object, "spec", "unsafeFlags", "mysqlSize")
	if !mysqlSize {
		t.Fatal("expected unsafeFlags.mysqlSize")
	}
	size, _, _ := unstructured.NestedInt64(cluster.Object, "spec", "mysql", "size")
	if size != 1 {
		t.Fatalf("unexpected mysql size: %d", size)
	}
	storageClass, _, _ := unstructured.NestedString(cluster.Object, "spec", "mysql", "volumeSpec", "persistentVolumeClaim", "storageClassName")
	if storageClass != "ceph-block" {
		t.Fatalf("unexpected storage class: %s", storageClass)
	}
	haproxyEnabled, _, _ := unstructured.NestedBool(cluster.Object, "spec", "proxy", "haproxy", "enabled")
	if !haproxyEnabled {
		t.Fatal("expected haproxy enabled")
	}
	routerEnabled, _, _ := unstructured.NestedBool(cluster.Object, "spec", "proxy", "router", "enabled")
	if routerEnabled {
		t.Fatal("expected router disabled")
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

func TestBuildMySQLSchemaCopyJob(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	job := MySQLPerconaRuntime{}.BuildSchemaCopyJob(spec, "app-main-app", branch)
	if job.Name != "app-pr-123-schema-copy" {
		t.Fatalf("unexpected job name: %s", job.Name)
	}
	container := job.Spec.Template.Spec.Containers[0]
	if container.Image != MySQLPerconaImage {
		t.Fatalf("unexpected image: %s", container.Image)
	}
	command := strings.Join(container.Command, "\n")
	for _, expected := range []string{
		"mysqldump",
		"--no-data",
		"--single-transaction",
		"--routines",
		"--events",
		"--triggers",
		"--set-gtid-purged=OFF",
		"CREATE DATABASE IF NOT EXISTS ${TARGET_DATABASE}",
	} {
		if !strings.Contains(command, expected) {
			t.Fatalf("expected command to contain %q:\n%s", expected, command)
		}
	}
	env := map[string]string{}
	for _, item := range container.Env {
		if item.ValueFrom != nil && item.ValueFrom.SecretKeyRef != nil {
			env[item.Name] = item.ValueFrom.SecretKeyRef.Name + "/" + item.ValueFrom.SecretKeyRef.Key
		} else {
			env[item.Name] = item.Value
		}
	}
	if env["SOURCE_HOST"] != "app-main-app/host" {
		t.Fatalf("unexpected source host env: %s", env["SOURCE_HOST"])
	}
	if env["TARGET_ROOT_PASSWORD"] != "app-pr-123-mysql-secrets/root" {
		t.Fatalf("unexpected target root env: %s", env["TARGET_ROOT_PASSWORD"])
	}
	if env["TARGET_PASSWORD"] != "app-pr-123-mysql-app-password/password" {
		t.Fatalf("unexpected target password env: %s", env["TARGET_PASSWORD"])
	}
	if env["TARGET_HOST"] != "app-pr-123-mysql-haproxy" {
		t.Fatalf("unexpected target host env: %s", env["TARGET_HOST"])
	}
}

func TestMySQLCleanupRefs(t *testing.T) {
	branch := testBranch()
	spec, err := SpecFromUnstructured(branch)
	if err != nil {
		t.Fatal(err)
	}
	refs := MySQLPerconaRuntime{}.CleanupRefs(spec)
	seen := map[string]string{}
	for _, ref := range refs {
		if ref.NamePrefix != "" {
			seen["SecretPrefix/"+ref.NamePrefix] = "SecretPrefix"
			continue
		}
		switch ref.Object.(type) {
		case *unstructured.Unstructured:
			kind := ref.Object.GetObjectKind().GroupVersionKind().Kind
			seen[kind+"/"+ref.Key.Name] = kind
		case *corev1.Secret:
			seen["Secret/"+ref.Key.Name] = "Secret"
		case *corev1.Service:
			seen["Service/"+ref.Key.Name] = "Service"
		case *corev1.PersistentVolumeClaim:
			seen["PersistentVolumeClaim/"+ref.Key.Name] = "PersistentVolumeClaim"
		}
	}
	if seen["PerconaServerMySQL/app-pr-123-mysql"] != "PerconaServerMySQL" {
		t.Fatalf("missing Percona cleanup ref: %#v", seen)
	}
	if seen["Secret/app-pr-123-mysql-app"] != "Secret" {
		t.Fatalf("missing connection Secret cleanup ref: %#v", seen)
	}
	if seen["Certificate/app-pr-123-mysql-ca-cert"] != "Certificate" {
		t.Fatalf("missing CA Certificate cleanup ref: %#v", seen)
	}
	if seen["SecretPrefix/app-pr-123-mysql-ca-cert-"] != "SecretPrefix" {
		t.Fatalf("missing generated CA Secret cleanup ref: %#v", seen)
	}
	if seen["Certificate/app-pr-123-mysql-ssl"] != "Certificate" {
		t.Fatalf("missing SSL Certificate cleanup ref: %#v", seen)
	}
	if seen["SecretPrefix/app-pr-123-mysql-ssl-"] != "SecretPrefix" {
		t.Fatalf("missing generated SSL Secret cleanup ref: %#v", seen)
	}
	if seen["PersistentVolumeClaim/datadir-app-pr-123-mysql-mysql-0"] != "PersistentVolumeClaim" {
		t.Fatalf("missing PVC cleanup ref: %#v", seen)
	}
}
