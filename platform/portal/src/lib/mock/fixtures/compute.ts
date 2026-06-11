import type { ComputeInstance } from '$lib/api/types';

export const computeInstances: ComputeInstance[] = [
  {
    name: 'debian-12-lan',
    projectId: 'blog',
    environment: 'dev',
    image: 'debian-12',
    size: 'small',
    power: 'Running',
    status: 'Ready',
    lanIp: '192.168.11.240',
    vmReady: true,
    sshReady: true,
    createdAt: '2026-06-08 18:30',
  },
  {
    name: 'nixos-lab',
    projectId: 'lab',
    environment: 'dev',
    image: 'nixos-26-05',
    size: 'small',
    power: 'Stopped',
    status: 'Ready',
    lanIp: '192.168.11.241',
    vmReady: true,
    sshReady: false,
    createdAt: '2026-06-11 11:15',
  },
];
