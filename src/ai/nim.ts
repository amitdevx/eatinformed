import OpenAI from 'openai';
import { ApiError } from '@/lib/api-error';

let instance: OpenAI | null = null;
const HEALTH_TTL_MS = 5 * 60 * 1000;
let lastTransportSuccessAt: number | null = null;
let lastValidatedSuccessAt: number | null = null;
let lastFailureAt: number | null = null;
let lastFailureCode: string | null = null;
let eventSeq = 0;
let lastValidatedSuccessSeq = 0;
let lastFailureSeq = 0;

export function getNimClient() {
  if (!instance && process.env.NVIDIA_API_KEY?.trim()) {
    instance = new OpenAI({
      apiKey: process.env.NVIDIA_API_KEY.trim(),
      baseURL: process.env.NVIDIA_BASE_URL || 'https://integrate.api.nvidia.com/v1',
      timeout: 32000,
      maxRetries: 0,
    });
  }
  return instance;
}

export const isNimConfigured = () => Boolean(getNimClient());

export function recordNimTransportSuccess(now = Date.now()) {
  lastTransportSuccessAt = now;
}

export function recordNimValidatedSuccess(now = Date.now()) {
  lastTransportSuccessAt = now;
  lastValidatedSuccessAt = now;
  lastValidatedSuccessSeq = ++eventSeq;
  lastFailureCode = null;
  lastFailureAt = null;
}

export function recordNimSuccess(now = Date.now()) {
  recordNimValidatedSuccess(now);
}

export function recordNimFailure(code: string, now = Date.now()) {
  lastFailureCode = code;
  lastFailureAt = now;
  lastFailureSeq = ++eventSeq;
}

export function resetNimClientForTests() {
  instance = null;
}

export function resetNimHealthForTests() {
  lastTransportSuccessAt = null;
  lastValidatedSuccessAt = null;
  lastFailureAt = null;
  lastFailureCode = null;
  eventSeq = 0;
  lastValidatedSuccessSeq = 0;
  lastFailureSeq = 0;
}

export function getNimHealth(now = Date.now()) {
  const configured = isNimConfigured();
  if (!configured) {
    return {
      configured: false,
      operational: 'offline' as const,
      scope: 'process_local' as const,
      lastFailureCode: 'ai_offline',
      lastFailureAt: null as number | null,
      lastSuccessAt: null as number | null,
      lastTransportSuccessAt: null as number | null,
    };
  }
  if (
    lastFailureAt &&
    now - lastFailureAt < HEALTH_TTL_MS &&
    (!lastValidatedSuccessAt || lastFailureAt > lastValidatedSuccessAt || (lastFailureAt === lastValidatedSuccessAt && lastFailureSeq > lastValidatedSuccessSeq))
  ) {
    return {
      configured: true,
      operational: 'degraded' as const,
      scope: 'process_local' as const,
      lastFailureCode,
      lastFailureAt,
      lastSuccessAt: lastValidatedSuccessAt,
      lastTransportSuccessAt,
    };
  }
  if (
    lastValidatedSuccessAt !== null &&
    (!lastFailureAt || lastValidatedSuccessAt > lastFailureAt || (lastValidatedSuccessAt === lastFailureAt && lastValidatedSuccessSeq > lastFailureSeq))
  ) {
    return {
      configured: true,
      operational: 'healthy' as const,
      scope: 'process_local' as const,
      lastFailureCode: null as string | null,
      lastFailureAt: null as number | null,
      lastSuccessAt: lastValidatedSuccessAt,
      lastTransportSuccessAt,
    };
  }
  // Cold instance with no verified schema-validated analysis, or expired failure with no recovery yet (R3-010).
  return {
    configured: true,
    operational: 'unknown' as const,
    scope: 'process_local' as const,
    lastFailureCode: lastFailureAt ? lastFailureCode : null,
    lastFailureAt,
    lastSuccessAt: lastValidatedSuccessAt,
    lastTransportSuccessAt,
  };
}

function sanitizeToken(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const cleaned = value.trim().replace(/[^a-zA-Z0-9_.:-]/g, '');
  return cleaned ? cleaned.slice(0, 64) : undefined;
}

function classifyCause(error: unknown) {
  const errObj = error && typeof error === 'object' ? (error as Record<string, unknown>) : null;
  const errorClass = sanitizeToken(error instanceof Error ? error.name : undefined) || 'UnknownError';
  const cause = errObj?.cause && typeof errObj.cause === 'object' ? (errObj.cause as Record<string, unknown>) : null;
  const causeCode = sanitizeToken(errObj?.code) || sanitizeToken(cause?.code) || sanitizeToken(cause?.name);
  const upstreamRequestId = sanitizeToken(errObj?.requestID) || sanitizeToken(errObj?.request_id);
  const message = error instanceof Error ? error.message : String(error ?? '');
  const isTimeout =
    errorClass === 'AbortError' ||
    errorClass === 'TimeoutError' ||
    errorClass === 'APIConnectionTimeoutError' ||
    causeCode === 'ETIMEDOUT' ||
    causeCode === 'UND_ERR_CONNECT_TIMEOUT' ||
    causeCode === 'UND_ERR_HEADERS_TIMEOUT' ||
    causeCode === 'UND_ERR_BODY_TIMEOUT' ||
    /timed?\s*out|timeout/i.test(message);
  return { errorClass, causeCode, upstreamRequestId, isTimeout, message };
}

function isModelUnavailableStatus(status: number | undefined, message: string): boolean {
  if (status === 404) return true;
  if (status !== 400 && status !== 422) return false;
  const mentionsModel = /\b(model|endpoint|deployment)\b|not found|unknown model|does not exist|decommission|retired|unsupported model/i.test(message);
  const mentionsPayload = /\b(image|base64|uri|data_url|pixel|content_type|mime)\b/i.test(message);
  return mentionsModel && !mentionsPayload;
}

export interface VisionAttemptOptions {
  max_tokens?: number;
  temperature?: number;
  top_p?: number;
  deadline?: number;
  attemptTimeoutMs?: number;
  requestId?: string;
  logicalAttempt?: number;
}

export function buildVisionRequestBody(
  model: string,
  messages: OpenAI.Chat.Completions.ChatCompletionMessageParam[],
  options: VisionAttemptOptions = {},
): Record<string, unknown> {
  return {
    model,
    messages,
    max_tokens: options.max_tokens || 3800,
    temperature: options.temperature ?? 0.05,
    top_p: options.top_p ?? 0.9,
    ...(/^nvidia\/nemotron-3/i.test(model) ? { chat_template_kwargs: { enable_thinking: false } } : {}),
  };
}

export async function callVisionAttempt(
  model: string,
  messages: OpenAI.Chat.Completions.ChatCompletionMessageParam[],
  options: VisionAttemptOptions = {},
): Promise<string> {
  const client = getNimClient();
  if (!client) {
    recordNimFailure('ai_offline');
    throw new ApiError(503, 'ai_offline', 'Food analysis is temporarily unavailable.');
  }
  const deadline = options.deadline || Date.now() + 52000;
  const remaining = deadline - Date.now();
  if (remaining < 1500) {
    recordNimFailure('upstream_timeout');
    throw new ApiError(504, 'upstream_timeout', 'Food analysis timed out.');
  }
  const timeoutMs = Math.max(1500, Math.min(options.attemptTimeoutMs ?? 26000, remaining));
  const signal = AbortSignal.timeout(timeoutMs);
  const start = Date.now();
  try {
    const response = await client.chat.completions.create(
      buildVisionRequestBody(model, messages, options) as unknown as OpenAI.Chat.Completions.ChatCompletionCreateParamsNonStreaming,
      { signal },
    );
    console.info(
      JSON.stringify({
        event: 'provider_call',
        requestId: options.requestId,
        model,
        logicalAttempt: options.logicalAttempt ?? 1,
        durationMs: Date.now() - start,
        timeoutMs,
        outcome: response.choices[0]?.finish_reason,
        tokens: response.usage?.total_tokens,
      }),
    );
    if (response.choices[0]?.finish_reason === 'length') {
      recordNimFailure('ai_output_truncated');
      throw new ApiError(502, 'ai_output_truncated', 'The analysis was incomplete. Please try again.');
    }
    const content = response.choices[0]?.message.content?.trim();
    if (content && content.length > 100000) {
      recordNimFailure('invalid_ai_output');
      throw new ApiError(502, 'invalid_ai_output', 'The analysis response was too large.');
    }
    if (!content) {
      recordNimFailure('invalid_ai_output');
      throw new ApiError(502, 'invalid_ai_output', 'The analysis response was incomplete.');
    }
    recordNimTransportSuccess();
    return content;
  } catch (error) {
    if (error instanceof ApiError) throw error;
    const status = error instanceof OpenAI.APIError ? error.status : undefined;
    const diag = classifyCause(error);
    const timedOut = signal.aborted || diag.isTimeout || error instanceof OpenAI.APIUserAbortError;
    const errorClass = signal.aborted && diag.errorClass === 'Error' ? 'TimeoutError' : diag.errorClass;
    console.warn(
      JSON.stringify({
        event: 'provider_failure',
        requestId: options.requestId,
        model,
        logicalAttempt: options.logicalAttempt ?? 1,
        status,
        errorClass,
        causeCode: diag.causeCode,
        upstreamRequestId: diag.upstreamRequestId,
        timeoutMs,
        remainingMs: Math.max(0, deadline - Date.now()),
        durationMs: Date.now() - start,
      }),
    );
    if (status === 401 || status === 403) {
      recordNimFailure('provider_authentication');
      throw new ApiError(503, 'provider_authentication', 'Food analysis is temporarily unavailable.');
    }
    if (isModelUnavailableStatus(status, diag.message)) {
      recordNimFailure('model_unavailable');
      throw new ApiError(503, 'model_unavailable', 'The selected analysis model is unavailable.');
    }
    if (status === 400 || status === 422) {
      recordNimFailure('provider_configuration');
      throw new ApiError(503, 'provider_configuration', 'Food analysis could not process this request.');
    }
    if (status === 429) {
      recordNimFailure('provider_rate_limited');
      throw new ApiError(503, 'provider_rate_limited', 'Food analysis is temporarily busy. Please try again.');
    }
    if (timedOut || !status) {
      const code = timedOut ? 'upstream_timeout' : 'provider_unavailable';
      const http = timedOut ? 504 : 502;
      recordNimFailure(code);
      throw new ApiError(http, code, 'Food analysis could not complete. Please try again later.');
    }
    recordNimFailure('provider_unavailable');
    throw new ApiError(502, 'provider_unavailable', 'Food analysis could not complete. Please try again later.');
  }
}

export async function callNimWithFallback(
  models: string[],
  messages: OpenAI.Chat.Completions.ChatCompletionMessageParam[],
  options: { max_tokens?: number; temperature?: number; top_p?: number; deadline?: number; requestId?: string; maxAttempts?: number } = {},
): Promise<string> {
  const deadline = options.deadline || Date.now() + 52000;
  const uniqueModels = Array.from(new Set(models.map(m => m.trim()).filter(Boolean)));
  const maxAttempts = Math.max(1, Math.min(2, options.maxAttempts ?? Math.max(1, uniqueModels.length)));
  let lastError: unknown;
  for (let attempt = 0; attempt < maxAttempts; attempt++) {
    const model = uniqueModels[Math.min(attempt, uniqueModels.length - 1)];
    try {
      return await callVisionAttempt(model, messages, { ...options, deadline, logicalAttempt: attempt + 1 });
    } catch (error) {
      lastError = error;
      const code = error instanceof ApiError ? error.code : '';
      const hasAlternate = attempt + 1 < maxAttempts && uniqueModels[attempt + 1] !== model;
      const canRetry = hasAlternate
        ? ['upstream_timeout', 'model_unavailable', 'provider_rate_limited', 'provider_unavailable', 'ai_output_truncated', 'invalid_ai_output'].includes(code)
        : ['provider_rate_limited', 'provider_unavailable', 'ai_output_truncated', 'invalid_ai_output'].includes(code);
      if (!canRetry || attempt === maxAttempts - 1 || deadline - Date.now() < 8000) throw error;
      await new Promise(resolve => setTimeout(resolve, 250 + Math.random() * 250));
    }
  }
  throw lastError instanceof Error ? lastError : new ApiError(502, 'provider_unavailable', 'Food analysis is temporarily unavailable.');
}

export function parseNIMResponse(content: string | null): unknown {
  if (content && content.length > 100000) throw new ApiError(502, 'invalid_ai_output', 'The analysis response was too large.');
  if (!content) throw new ApiError(502, 'invalid_ai_output', 'The analysis response was empty.');
  // Accept only complete JSON, optionally preceded by a closed <think>...</think> block or wrapped in one Markdown fence.
  const withoutThink = content.trim().replace(/^<think>[\s\S]*?<\/think>\s*/i, '');
  const trimmed = withoutThink.trim();
  const fenced = /^```(?:json)?\s*([\s\S]*?)\s*```$/.exec(trimmed);
  try {
    const value = JSON.parse(fenced ? fenced[1] : trimmed);
    if (!value || Array.isArray(value) || typeof value !== 'object') throw new Error();
    return value;
  } catch { throw new ApiError(502, 'invalid_ai_output', 'The analysis response was invalid.'); }
}
