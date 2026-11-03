import type {
  D1Database,
  DurableObjectNamespace,
} from "@cloudflare/workers-types";
export interface WorkerEnv {
  DIRECTORY_DB?: D1Database;
  WORKSPACES?: DurableObjectNamespace;
  AUTH_DB: D1Database;
  AUTH_SECRET: string;
  AUTH_EMAIL_FROM: string;
  EMAIL: {
    send(message: {
      from: string;
      to: string;
      subject: string;
      text: string;
    }): Promise<unknown>;
  };
  ASSETS: { fetch(request: Request): Promise<Response> };
  APPLE_CLIENT_ID?: string;
  APPLE_CLIENT_SECRET?: string;
  LOGIN_GOOGLE_CLIENT_ID?: string;
  LOGIN_GOOGLE_CLIENT_SECRET?: string;
  MICROSOFT_CLIENT_ID?: string;
  MICROSOFT_CLIENT_SECRET?: string;
  WEB_ORIGIN: string;
  PUBLIC_URL: string;
  OPENAI_API_KEY?: string;
  ENABLE_LIVE?: string;
  RETAIN_VOICE_TRANSCRIPTS?: string;
  VOICE_MONTHLY_START_CAP?: string;
  ENABLE_ASSISTANT?: string;
  ENABLE_LEARNING?: string;
  LEARNING_MODE?: string;
  LEARNING_TASK_CAP?: string;
  REASONING_MODEL?: string;
  VOICE_REASONING_MODEL?: string;
  AI_TASK_CAP?: string;
  GOOGLE_CLIENT_ID?: string;
  GOOGLE_CLIENT_SECRET?: string;
  GOOGLE_TEST_MAILBOX?: string;
  TOKEN_KEY?: string;
}
