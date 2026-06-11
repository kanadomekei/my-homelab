import { z } from 'zod';

export const createDatabaseSchema = z.object({
  name: z
    .string()
    .min(1)
    .max(63)
    .regex(/^[a-z0-9]([-a-z0-9]*[a-z0-9])?$/),
  engine: z.enum(['postgres', 'mysql']),
  environment: z.enum(['dev', 'preview', 'prod']),
});

export type CreateDatabaseInput = z.infer<typeof createDatabaseSchema>;
