export interface Database {
  query(sql: string, params?: any[]): Promise<{ rows: Record<string, any>[] }>;
  transaction<T>(fn: (db: Database) => Promise<T>): Promise<T>;
}
