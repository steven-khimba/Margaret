export interface Database {
  query(
    sql: string,
    params?: unknown[],
  ): Promise<{ rows: Record<string, unknown>[] }>;
  transaction<T>(fn: (db: Database) => Promise<T>): Promise<T>;
}
