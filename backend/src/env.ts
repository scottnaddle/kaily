export interface Env {
  QUOTA_KV: KVNamespace;
  ANTHROPIC_API_KEY?: string;
  ANTHROPIC_MODEL?: string;
  GEMINI_API_KEY?: string;
  GEMINI_MODEL?: string;
  LLM_PROVIDER?: string;
  DAILY_LIMIT?: string;
  MONTHLY_LIMIT?: string;
  MAX_INPUT_CHARS?: string;
  APP_ATTEST_ENFORCE?: string;
  BETA_TOKEN_SECRET?: string;
  REVENUECAT_SECRET_KEY?: string;
  PROXY_AUTH_TOKEN?: string;
  PROXY_AUTH_TOKENS?: string;
  REVIEW_DEMO_CODES?: string;
  JWT_SECRET?: string;
  APPLE_ALLOW_UNVERIFIED_DEV_JWS?: string;
  APPLE_JWS_PUBLIC_KEY?: string;
  APPLE_BUNDLE_ID?: string;
}

export type FetchLike = (
  input: string | Request,
  init?: RequestInit
) => Promise<Response>;
