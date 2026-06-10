package branch

import (
	"context"
	"crypto/rand"
	"fmt"
	"math/big"

	batchv1 "k8s.io/api/batch/v1"
	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/apimachinery/pkg/types"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

const (
	MySQLPerconaImage   = "percona/percona-server:8.4.8-8.1"
	MySQLHAProxyImage   = "percona/haproxy:2.8.18-1"
	mysqlPasswordLength = 32
)

var PerconaServerMySQLGVK = schema.GroupVersionKind{
	Group:   "ps.percona.com",
	Version: "v1",
	Kind:    "PerconaServerMySQL",
}

var CertificateGVK = schema.GroupVersionKind{
	Group:   "cert-manager.io",
	Version: "v1",
	Kind:    "Certificate",
}

type MySQLPerconaRuntime struct{}

func (MySQLPerconaRuntime) ID() string {
	return RuntimeMySQLPercona
}

func (MySQLPerconaRuntime) Engine() string {
	return EngineMySQL
}

func (adapter MySQLPerconaRuntime) ReconcileRuntime(ctx context.Context, c client.Client, spec BranchSpec, branch *unstructured.Unstructured) error {
	password, err := adapter.ensureAppPasswordSecret(ctx, c, spec, branch)
	if err != nil {
		return err
	}
	if err := reconcileUnstructured(ctx, c, adapter.BuildCluster(spec, branch)); err != nil {
		return err
	}
	return adapter.ensureConnectionSecret(ctx, c, spec, branch, password)
}

func (adapter MySQLPerconaRuntime) RuntimeReady(ctx context.Context, c client.Client, spec BranchSpec) (bool, error) {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(PerconaServerMySQLGVK)
	if err := c.Get(ctx, types.NamespacedName{Namespace: spec.Namespace, Name: adapter.RuntimeResourceName(spec)}, cluster); err != nil {
		return false, err
	}
	state, _, _ := unstructured.NestedString(cluster.Object, "status", "state")
	return state == "ready", nil
}

func (MySQLPerconaRuntime) RuntimeResourceName(spec BranchSpec) string {
	return boundedDNSLabel(fmt.Sprintf("%s-mysql", spec.Name), 52)
}

func (adapter MySQLPerconaRuntime) RWServiceName(spec BranchSpec) string {
	return fmt.Sprintf("%s-haproxy", adapter.RuntimeResourceName(spec))
}

func (adapter MySQLPerconaRuntime) ConnectionSecretName(spec BranchSpec) string {
	return boundedDNSLabel(fmt.Sprintf("%s-%s", adapter.RuntimeResourceName(spec), spec.Owner), 63)
}

func (adapter MySQLPerconaRuntime) RuntimeSecretName(spec BranchSpec) string {
	return fmt.Sprintf("%s-secrets", adapter.RuntimeResourceName(spec))
}

func (adapter MySQLPerconaRuntime) AppPasswordSecretName(spec BranchSpec) string {
	return fmt.Sprintf("%s-app-password", adapter.RuntimeResourceName(spec))
}

func (adapter MySQLPerconaRuntime) BuildCluster(spec BranchSpec, branch *unstructured.Unstructured) *unstructured.Unstructured {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(PerconaServerMySQLGVK)
	cluster.SetName(adapter.RuntimeResourceName(spec))
	cluster.SetNamespace(spec.Namespace)
	cluster.SetLabels(childLabels(spec, adapter))
	cluster.SetOwnerReferences(ownerRefs(branch))
	cluster.Object["spec"] = map[string]any{
		"crVersion":      "1.1.0",
		"secretsName":    adapter.RuntimeSecretName(spec),
		"updateStrategy": "SmartUpdate",
		"unsafeFlags": map[string]any{
			"mysqlSize": true,
			"proxySize": true,
		},
		"mysql": map[string]any{
			"clusterType":     "group-replication",
			"autoRecovery":    true,
			"size":            int64(1),
			"image":           MySQLPerconaImage,
			"imagePullPolicy": "IfNotPresent",
			"gracePeriod":     int64(60),
			"resources": map[string]any{
				"requests": map[string]any{
					"cpu":    "250m",
					"memory": "512Mi",
				},
				"limits": map[string]any{
					"cpu":    "1",
					"memory": "4Gi",
				},
			},
			"exposePrimary": map[string]any{
				"enabled": true,
			},
			"volumeSpec": map[string]any{
				"persistentVolumeClaim": map[string]any{
					"storageClassName": spec.StorageClass,
					"resources": map[string]any{
						"requests": map[string]any{
							"storage": spec.StorageSize,
						},
					},
				},
			},
		},
		"proxy": map[string]any{
			"haproxy": map[string]any{
				"enabled":         true,
				"size":            int64(1),
				"image":           MySQLHAProxyImage,
				"imagePullPolicy": "IfNotPresent",
				"resources": map[string]any{
					"requests": map[string]any{
						"cpu":    "100m",
						"memory": "128Mi",
					},
					"limits": map[string]any{
						"cpu":    "500m",
						"memory": "512Mi",
					},
				},
			},
			"router": map[string]any{
				"enabled": false,
			},
		},
		"pmm": map[string]any{
			"enabled": false,
		},
		"backup": map[string]any{
			"enabled": false,
			"pitr": map[string]any{
				"enabled": false,
			},
		},
	}
	return cluster
}

func (adapter MySQLPerconaRuntime) BuildSchemaCopyJob(spec BranchSpec, sourceSecretName string, branch *unstructured.Unstructured) *batchv1.Job {
	name := SchemaCopyJobName(spec)
	labels := childLabels(spec, adapter)
	labels[SchemaCopyJobLabel] = name
	nonRoot := true
	user := int64(1001)
	fsGroup := int64(1001)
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
							Image:           MySQLPerconaImage,
							ImagePullPolicy: corev1.PullIfNotPresent,
							Command: []string{
								"/bin/bash",
								"-ec",
								`mysql_ready=false
for i in $(seq 1 120); do
  if MYSQL_PWD="$TARGET_ROOT_PASSWORD" mysql -h "$TARGET_HOST" -uroot -e "SELECT 1" >/dev/null 2>&1; then
    mysql_ready=true
    break
  fi
  sleep 5
done
if [ "$mysql_ready" != "true" ]; then
  echo "Timed out waiting for MySQL at $TARGET_HOST" >&2
  exit 1
fi
MYSQL_PWD="$TARGET_ROOT_PASSWORD" mysql -h "$TARGET_HOST" -uroot <<SQL
CREATE DATABASE IF NOT EXISTS ${TARGET_DATABASE};
CREATE USER IF NOT EXISTS '${TARGET_USERNAME}'@'%' IDENTIFIED BY '${TARGET_PASSWORD}';
ALTER USER '${TARGET_USERNAME}'@'%' IDENTIFIED BY '${TARGET_PASSWORD}';
GRANT ALL PRIVILEGES ON ${TARGET_DATABASE}.* TO '${TARGET_USERNAME}'@'%';
FLUSH PRIVILEGES;
SQL
MYSQL_PWD="$SOURCE_PASSWORD" mysqldump \
  -h "$SOURCE_HOST" \
  -u"$SOURCE_USERNAME" \
  --no-data \
  --single-transaction \
  --routines \
  --events \
  --triggers \
  --set-gtid-purged=OFF \
  "$SOURCE_DATABASE" | MYSQL_PWD="$TARGET_PASSWORD" mysql -h "$TARGET_HOST" -u"$TARGET_USERNAME" "$TARGET_DATABASE"`,
							},
							Env: []corev1.EnvVar{
								secretEnv("SOURCE_HOST", sourceSecretName, "host"),
								secretEnv("SOURCE_USERNAME", sourceSecretName, "username"),
								secretEnv("SOURCE_PASSWORD", sourceSecretName, "password"),
								secretEnv("SOURCE_DATABASE", sourceSecretName, "database"),
								{Name: "TARGET_HOST", Value: adapter.RWServiceName(spec)},
								{Name: "TARGET_DATABASE", Value: spec.DatabaseName},
								{Name: "TARGET_USERNAME", Value: spec.Owner},
								secretEnv("TARGET_PASSWORD", adapter.AppPasswordSecretName(spec), "password"),
								secretEnv("TARGET_ROOT_PASSWORD", adapter.RuntimeSecretName(spec), "root"),
								{Name: "HOME", Value: "/tmp"},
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

func (adapter MySQLPerconaRuntime) CleanupRefs(spec BranchSpec) []ObjectRef {
	cluster := &unstructured.Unstructured{}
	cluster.SetGroupVersionKind(PerconaServerMySQLGVK)
	refs := []ObjectRef{
		{
			Key:    types.NamespacedName{Namespace: spec.Namespace, Name: adapter.RuntimeResourceName(spec)},
			Object: cluster,
		},
	}
	for _, name := range []string{
		fmt.Sprintf("%s-ca-cert", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-ssl", adapter.RuntimeResourceName(spec)),
	} {
		certificate := &unstructured.Unstructured{}
		certificate.SetGroupVersionKind(CertificateGVK)
		refs = append(refs, ObjectRef{
			Key:    types.NamespacedName{Namespace: spec.Namespace, Name: name},
			Object: certificate,
		})
	}
	for _, prefix := range []string{
		fmt.Sprintf("%s-ca-cert-", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-ssl-", adapter.RuntimeResourceName(spec)),
	} {
		refs = append(refs, ObjectRef{
			Key:        types.NamespacedName{Namespace: spec.Namespace},
			Object:     &corev1.Secret{},
			NamePrefix: prefix,
		})
	}
	for _, name := range []string{
		adapter.AppPasswordSecretName(spec),
		adapter.ConnectionSecretName(spec),
		adapter.RuntimeSecretName(spec),
		fmt.Sprintf("internal-%s", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-ca-cert", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-ssl", adapter.RuntimeResourceName(spec)),
	} {
		refs = append(refs, ObjectRef{
			Key:    types.NamespacedName{Namespace: spec.Namespace, Name: name},
			Object: &corev1.Secret{},
		})
	}
	for _, name := range []string{
		adapter.RWServiceName(spec),
		fmt.Sprintf("%s-mysql", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-mysql-primary", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-mysql-proxy", adapter.RuntimeResourceName(spec)),
		fmt.Sprintf("%s-mysql-unready", adapter.RuntimeResourceName(spec)),
	} {
		refs = append(refs, ObjectRef{
			Key:    types.NamespacedName{Namespace: spec.Namespace, Name: name},
			Object: &corev1.Service{},
		})
	}
	refs = append(refs, ObjectRef{
		Key:    types.NamespacedName{Namespace: spec.Namespace, Name: fmt.Sprintf("datadir-%s-mysql-0", adapter.RuntimeResourceName(spec))},
		Object: &corev1.PersistentVolumeClaim{},
	})
	return refs
}

func (adapter MySQLPerconaRuntime) StatusFields(spec BranchSpec) map[string]any {
	return map[string]any{
		"clusterName":          adapter.RuntimeResourceName(spec),
		"rwServiceName":        adapter.RWServiceName(spec),
		"connectionSecretName": adapter.ConnectionSecretName(spec),
		"schemaCopyJobName":    SchemaCopyJobName(spec),
	}
}

func (adapter MySQLPerconaRuntime) ProvisioningMessage(spec BranchSpec) string {
	return fmt.Sprintf("branch PerconaServerMySQL cluster %s is not ready yet", adapter.RuntimeResourceName(spec))
}

func (adapter MySQLPerconaRuntime) ensureAppPasswordSecret(ctx context.Context, c client.Client, spec BranchSpec, branch *unstructured.Unstructured) (string, error) {
	key := types.NamespacedName{Namespace: spec.Namespace, Name: adapter.AppPasswordSecretName(spec)}
	current := &corev1.Secret{}
	if err := c.Get(ctx, key, current); err == nil {
		if password := string(current.Data["password"]); password != "" {
			return password, nil
		}
		password, err := randomPassword(mysqlPasswordLength)
		if err != nil {
			return "", err
		}
		if current.Data == nil {
			current.Data = map[string][]byte{}
		}
		current.Data["password"] = []byte(password)
		return password, c.Update(ctx, current)
	} else if !apierrors.IsNotFound(err) {
		return "", err
	}
	password, err := randomPassword(mysqlPasswordLength)
	if err != nil {
		return "", err
	}
	secret := &corev1.Secret{
		ObjectMeta: metav1.ObjectMeta{
			Name:            key.Name,
			Namespace:       key.Namespace,
			Labels:          childLabels(spec, adapter),
			OwnerReferences: ownerRefs(branch),
		},
		Type: corev1.SecretTypeOpaque,
		Data: map[string][]byte{"password": []byte(password)},
	}
	return password, c.Create(ctx, secret)
}

func (adapter MySQLPerconaRuntime) ensureConnectionSecret(ctx context.Context, c client.Client, spec BranchSpec, branch *unstructured.Unstructured, password string) error {
	key := types.NamespacedName{Namespace: spec.Namespace, Name: adapter.ConnectionSecretName(spec)}
	data := map[string][]byte{
		"host":     []byte(fmt.Sprintf("%s.%s.svc.cluster.local", adapter.RWServiceName(spec), spec.Namespace)),
		"port":     []byte("3306"),
		"database": []byte(spec.DatabaseName),
		"username": []byte(spec.Owner),
		"password": []byte(password),
		"uri":      []byte(fmt.Sprintf("mysql://%s:%s@%s.%s.svc.cluster.local:3306/%s", spec.Owner, password, adapter.RWServiceName(spec), spec.Namespace, spec.DatabaseName)),
	}
	current := &corev1.Secret{}
	if err := c.Get(ctx, key, current); err == nil {
		current.Labels = childLabels(spec, adapter)
		current.Data = data
		current.Type = corev1.SecretTypeOpaque
		return c.Update(ctx, current)
	} else if !apierrors.IsNotFound(err) {
		return err
	}
	secret := &corev1.Secret{
		ObjectMeta: metav1.ObjectMeta{
			Name:            key.Name,
			Namespace:       key.Namespace,
			Labels:          childLabels(spec, adapter),
			OwnerReferences: ownerRefs(branch),
		},
		Type: corev1.SecretTypeOpaque,
		Data: data,
	}
	return c.Create(ctx, secret)
}

func secretEnv(name, secretName, key string) corev1.EnvVar {
	return corev1.EnvVar{
		Name: name,
		ValueFrom: &corev1.EnvVarSource{SecretKeyRef: &corev1.SecretKeySelector{
			LocalObjectReference: corev1.LocalObjectReference{Name: secretName},
			Key:                  key,
		}},
	}
}

func randomPassword(length int) (string, error) {
	const alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	result := make([]byte, length)
	max := big.NewInt(int64(len(alphabet)))
	for i := range result {
		n, err := rand.Int(rand.Reader, max)
		if err != nil {
			return "", err
		}
		result[i] = alphabet[n.Int64()]
	}
	return string(result), nil
}
