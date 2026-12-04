export function scanRetryPolicy(status: number, data: Record<string, unknown>): 'same-attempt' | 'new-attempt' {
  if (data.retryDisposition === 'same_key' || data.retryDisposition === 'wait_quota' || data.retryDisposition === 'reauth') {
    return 'same-attempt';
  }
  if (data.retryDisposition === 'new_attempt') return 'new-attempt';
  if (data.operationState === 'complete') return 'new-attempt';
  if (status >= 400 && status < 500 && ![401, 409, 429].includes(status)) return 'new-attempt';
  return 'same-attempt';
}
