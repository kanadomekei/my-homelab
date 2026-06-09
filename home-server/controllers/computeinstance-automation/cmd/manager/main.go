package main

import (
	"flag"
	"os"

	batchv1 "k8s.io/api/batch/v1"
	"k8s.io/apimachinery/pkg/runtime"
	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/cache"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/healthz"
	"sigs.k8s.io/controller-runtime/pkg/log/zap"
	metricsserver "sigs.k8s.io/controller-runtime/pkg/metrics/server"

	"github.com/kanadome/my-cozystack/home-server/controllers/computeinstance-automation/internal/backup"
	"github.com/kanadome/my-cozystack/home-server/controllers/computeinstance-automation/internal/restore"
	"github.com/kanadome/my-cozystack/home-server/controllers/computeinstance-automation/internal/schedule"
)

func main() {
	var metricsAddr string
	var leaderElection bool
	var controllerNamespace string
	var watchLabelSelector string
	flag.StringVar(&metricsAddr, "metrics-bind-address", ":8080", "The address the metric endpoint binds to.")
	flag.BoolVar(&leaderElection, "leader-elect", false, "Enable leader election for controller manager.")
	flag.StringVar(&controllerNamespace, "controller-namespace", schedule.DefaultControllerNS, "Namespace for generated CronJobs.")
	flag.StringVar(&watchLabelSelector, "watch-label-selector", "", "Optional label selector for ComputeInstance automation API requests.")
	opts := zap.Options{Development: true}
	opts.BindFlags(flag.CommandLine)
	flag.Parse()

	ctrl.SetLogger(zap.New(zap.UseFlagOptions(&opts)))

	scheme := runtime.NewScheme()
	must(clientgoscheme.AddToScheme(scheme))
	must(batchv1.AddToScheme(scheme))

	mgr, err := ctrl.NewManager(ctrl.GetConfigOrDie(), ctrl.Options{
		Scheme:                 scheme,
		Cache:                  cacheOptions(controllerNamespace),
		Metrics:                metricsserver.Options{BindAddress: metricsAddr},
		LeaderElection:         leaderElection,
		LeaderElectionID:       "computeinstance-automation.platform.kanadome.com",
		HealthProbeBindAddress: ":8081",
	})
	must(err)

	scheduleReconciler := &schedule.Reconciler{
		Client:              mgr.GetClient(),
		Scheme:              mgr.GetScheme(),
		ControllerNamespace: controllerNamespace,
		WatchLabelSelector:  watchLabelSelector,
	}
	must(scheduleReconciler.SetupWithManager(mgr))
	backupReconciler := &backup.Reconciler{
		Client:              mgr.GetClient(),
		Scheme:              mgr.GetScheme(),
		ControllerNamespace: controllerNamespace,
		WatchLabelSelector:  watchLabelSelector,
	}
	must(backupReconciler.SetupWithManager(mgr))
	restoreReconciler := &restore.Reconciler{
		Client:              mgr.GetClient(),
		Scheme:              mgr.GetScheme(),
		ControllerNamespace: controllerNamespace,
		WatchLabelSelector:  watchLabelSelector,
	}
	must(restoreReconciler.SetupWithManager(mgr))
	must(mgr.AddHealthzCheck("healthz", healthz.Ping))
	must(mgr.AddReadyzCheck("readyz", healthz.Ping))

	if err := mgr.Start(ctrl.SetupSignalHandler()); err != nil {
		ctrl.Log.Error(err, "manager exited")
		os.Exit(1)
	}
}

func must(err error) {
	if err != nil {
		ctrl.Log.Error(err, "fatal error")
		os.Exit(1)
	}
}

func cacheOptions(controllerNamespace string) cache.Options {
	return cache.Options{
		ByObject: map[client.Object]cache.ByObject{
			&batchv1.CronJob{}: {
				Namespaces: map[string]cache.Config{
					controllerNamespace: {},
				},
			},
			&batchv1.Job{}: {
				Namespaces: map[string]cache.Config{
					controllerNamespace: {},
				},
			},
		},
	}
}
