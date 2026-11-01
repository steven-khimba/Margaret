export interface SchedulerStorage {
  get<T>(key: string): Promise<T | undefined>;
  put(key: string, value: number): Promise<void>;
  delete(key: string): Promise<boolean>;
  setAlarm(when: number): Promise<void>;
}
// Alarm updates are serialised. Each subsystem owns its deadline, so one cannot
// overwrite a nearer call-expiry or hangup-retry alarm with a learning deadline.
export class WorkspaceScheduler {
  private tail: Promise<void> = Promise.resolve();
  constructor(private readonly storage: SchedulerStorage) {}
  schedule(kind: "voice" | "learning", when: number) {
    const operation = this.tail.then(async () => {
      await this.storage.put("deadline:" + kind, when);
      await this.arm();
    });
    this.tail = operation.catch(() => {});
    return operation;
  }
  async consumed(kind: "voice" | "learning") {
    await this.tail;
    await this.storage.delete("deadline:" + kind);
  }
  async arm() {
    const dates = await Promise.all([
      this.storage.get<number>("deadline:voice"),
      this.storage.get<number>("deadline:learning"),
    ]);
    const next = dates.filter((d): d is number => d !== undefined);
    if (next.length) {
      await this.storage.setAlarm(
        Math.max(Date.now() + 100, Math.min(...next)),
      );
    }
  }
}
