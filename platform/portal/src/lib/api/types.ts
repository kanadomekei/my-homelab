export type EnvironmentName = 'dev' | 'preview' | 'prod';

export type Tenant = {
  id: string;
  name: string;
  kind: 'personal' | 'organization';
};

export type Project = {
  id: string;
  name: string;
  tenant: string;
};

export type Environment = {
  name: EnvironmentName;
  namespace: string;
  projectId: string;
  tenantId: string;
  purpose: 'development' | 'production' | 'preview';
};

export type ResourceStatus =
  | 'Ready'
  | 'Healthy'
  | 'Provisioning'
  | 'Updating'
  | 'Failed'
  | 'Deleting'
  | 'Running'
  | 'Stopped';

export type DatabaseEngine = 'PostgreSQL' | 'MySQL';

export type DatabaseRuntime = 'postgres-cloudnativepg' | 'mysql-percona';

export type DatabaseInstance = {
  name: string;
  projectId: string;
  environment: EnvironmentName;
  engine: DatabaseEngine;
  runtime: DatabaseRuntime;
  version: string;
  status: Extract<ResourceStatus, 'Ready' | 'Healthy' | 'Provisioning' | 'Failed'>;
  size: 'small' | 'medium';
  storageGiB: number;
  branchCount: number;
  createdAt: string;
  connectionSecretName: string;
};

export type DatabaseBranch = {
  name: string;
  parentDatabase: string;
  projectId: string;
  environment: EnvironmentName;
  mode: 'SchemaOnly';
  status: Extract<ResourceStatus, 'Ready' | 'Provisioning' | 'Failed' | 'Deleting'>;
  ttlHours: number;
  createdAt: string;
};

export type ComputeInstance = {
  name: string;
  projectId: string;
  environment: EnvironmentName;
  image: 'debian-12' | 'ubuntu-24-04' | 'nixos-26-05';
  size: 'small' | 'medium';
  power: 'Running' | 'Stopped';
  status: Extract<ResourceStatus, 'Ready' | 'Provisioning' | 'Failed'>;
  lanIp: string;
  vmReady: boolean;
  sshReady: boolean;
  createdAt: string;
};

export type Application = {
  name: string;
  projectId: string;
  environment: EnvironmentName;
  runtime: 'container' | 'function';
  status: Extract<ResourceStatus, 'Ready' | 'Provisioning' | 'Failed'>;
  url: string;
  databaseRefs: string[];
  createdAt: string;
};

export type ActivityEvent = {
  id: string;
  time: string;
  timestamp: string;
  actor: string;
  action: string;
  resourceType:
    | 'DatabaseInstance'
    | 'DatabaseBranch'
    | 'ComputeInstance'
    | 'Environment'
    | 'Secret'
    | 'Approval';
  resource: string;
  environment: EnvironmentName;
  result: 'success' | 'waiting' | 'failed';
};

export type ApprovalRequest = {
  id: string;
  title: string;
  requester: string;
  resourceType: 'DatabaseInstance' | 'ComputeInstance' | 'Environment';
  resourceName: string;
  environment: EnvironmentName;
  status: 'Pending' | 'Approved' | 'Rejected';
  createdAt: string;
};

export type ConnectionSecret = {
  resourceName: string;
  environment: EnvironmentName;
  secretName: string;
  canReveal: boolean;
  requiresConfirmation: boolean;
  fields: {
    host: string;
    port: string;
    database?: string;
    username: string;
    passwordMasked: string;
    uriMasked: string;
  };
};

export type MockScenario = 'default' | 'empty' | 'error' | 'pending-approval';

export type MockResult<T> = {
  scenario: MockScenario;
  data: T;
  error?: string;
};
