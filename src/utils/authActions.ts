import { signOut, type Auth, type User } from 'firebase/auth';

export async function createUserProfileDocument(user: User) {
  const token = await user.getIdToken();
  const name = user.displayName?.trim() || user.email?.split('@')[0] || 'User';
  const payload: Record<string, string> = { name };
  if (user.email) payload.email = user.email;
  const response = await fetch('/api/profile', {
    method: 'PUT',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  if (!response.ok) throw new Error('Could not create your account profile. Please retry.');
}

export async function terminateWebSession(
  firebaseAuth: Auth | null | undefined,
  options: { revokeAll?: boolean } = {},
): Promise<{ sdkSignedOut: boolean; cookieCleared: boolean }> {
  let sdkSignedOut = true;
  if (firebaseAuth) {
    try {
      await signOut(firebaseAuth);
    } catch {
      sdkSignedOut = false;
    }
  }
  try {
    const response = await fetch('/api/auth/logout', {
      method: 'POST',
      credentials: 'same-origin',
      ...(options.revokeAll
        ? { headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ revokeAll: true }) }
        : {}),
    });
    return { sdkSignedOut, cookieCleared: response.ok };
  } catch {
    return { sdkSignedOut, cookieCleared: false };
  }
}
