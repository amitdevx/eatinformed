import type { User } from 'firebase/auth';
export async function createUserProfileDocument(user: User) {
  const token = await user.getIdToken();
  // First check if profile exists (GET), if not create it (PATCH) (EI-149).
  const getResp = await fetch('/api/profile', { headers: { Authorization: `Bearer ${token}` } });
  if (!getResp.ok) throw new Error('Could not load your account profile. Please retry.');
  const getData = await getResp.json().catch(() => ({}));
  if (!getData.profile || Object.keys(getData.profile).length === 0) {
    const name = user.displayName?.trim() || user.email?.split('@')[0] || 'User';
    const handleBase = name.toLowerCase().replace(/[^a-z0-9_]/g, '').substring(0, 20) || 'user';
    for (let attempt = 0; attempt < 3; attempt += 1) {
      const suffix = crypto.randomUUID().replaceAll('-', '').slice(0, 4);
      const handle = `${handleBase.slice(0, 15)}_${suffix}`;
      const response = await fetch('/api/profile', {
        method: 'PATCH',
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ name, handle }),
      });
      if (response.ok) return;
      if (response.status !== 409) throw new Error('Could not create your account profile. Please retry.');
    }
    throw new Error('Could not reserve a unique profile handle. Please retry.');
  }
}
