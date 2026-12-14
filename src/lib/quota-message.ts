type QuotaResponse = {
  error?: unknown;
  nextAvailableAt?: unknown;
  retryAfterSeconds?: unknown;
  customerQuota?: { nextAvailableAt?: unknown };
};

/** Formats authoritative Cloud quota reset metadata returned by the server. */
export function quotaMessage(data: QuotaResponse, locale?: string): string {
  const nestedNext = data.customerQuota?.nextAvailableAt;
  const nextAt = typeof data.nextAvailableAt === 'number' ? data.nextAvailableAt :
    typeof nestedNext === 'number' ? nestedNext : null;
  const retrySeconds = typeof data.retryAfterSeconds === 'number' ? data.retryAfterSeconds : null;
  const fallback = typeof data.error === 'string' ? data.error : 'Your scan allowance is exhausted.';
  if (nextAt !== null) {
    return `${fallback} Next scan available at ${new Date(nextAt).toLocaleTimeString(locale)}.`;
  }
  if (retrySeconds !== null && retrySeconds > 0) {
    return `${fallback} Try again in ${Math.ceil(retrySeconds / 60)} min.`;
  }
  return fallback;
}
