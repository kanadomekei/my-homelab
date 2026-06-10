package branch

import (
	"context"
	"fmt"

	batchv1 "k8s.io/api/batch/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/types"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

const (
	EnginePostgres               = "postgres"
	EngineMySQL                  = "mysql"
	RuntimePostgresCloudNativePG = "postgres-cloudnativepg"
	RuntimeMySQLPercona          = "mysql-percona"
	RuntimeLabel                 = "platform.kanadome.com/database-runtime"
)

type RuntimeAdapter interface {
	ID() string
	Engine() string
	ReconcileRuntime(ctx context.Context, c client.Client, spec BranchSpec, branch *unstructured.Unstructured) error
	RuntimeReady(ctx context.Context, c client.Client, spec BranchSpec) (bool, error)
	RuntimeResourceName(spec BranchSpec) string
	RWServiceName(spec BranchSpec) string
	ConnectionSecretName(spec BranchSpec) string
	BuildSchemaCopyJob(spec BranchSpec, sourceSecretName string, branch *unstructured.Unstructured) *batchv1.Job
	CleanupRefs(spec BranchSpec) []ObjectRef
	StatusFields(spec BranchSpec) map[string]any
	ProvisioningMessage(spec BranchSpec) string
}

type ObjectRef struct {
	Key        types.NamespacedName
	Object     client.Object
	NamePrefix string
}

func RuntimeAdapterForSource(source *unstructured.Unstructured) (RuntimeAdapter, error) {
	runtimeID, _, _ := unstructured.NestedString(source.Object, "spec", "runtime")
	engine, _, _ := unstructured.NestedString(source.Object, "spec", "engine")
	if runtimeID == "" {
		switch engine {
		case "", EnginePostgres:
			runtimeID = RuntimePostgresCloudNativePG
		case EngineMySQL:
			runtimeID = RuntimeMySQLPercona
		default:
			return nil, fmt.Errorf("no default database runtime for engine %q", engine)
		}
	}
	return RuntimeAdapterForID(runtimeID)
}

func RuntimeAdapterForID(runtimeID string) (RuntimeAdapter, error) {
	switch runtimeID {
	case RuntimePostgresCloudNativePG:
		return PostgresCloudNativePGRuntime{}, nil
	case RuntimeMySQLPercona:
		return MySQLPerconaRuntime{}, nil
	default:
		return nil, fmt.Errorf("unsupported database runtime %q", runtimeID)
	}
}

func defaultRuntimeAdapter() RuntimeAdapter {
	return PostgresCloudNativePGRuntime{}
}

func childLabels(spec BranchSpec, adapter RuntimeAdapter) map[string]string {
	return map[string]string{
		"app.kubernetes.io/name":    AppNameLabel,
		"app.kubernetes.io/part-of": AppPartOfLabel,
		BranchNameLabel:             spec.Name,
		SourceNameLabel:             spec.SourceName,
		TemporaryLabel:              "true",
		RuntimeLabel:                adapter.ID(),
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
