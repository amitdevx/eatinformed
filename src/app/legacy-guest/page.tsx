'use client';

import { useState, type FormEvent } from 'react';
import { EmailAuthProvider, linkWithCredential } from 'firebase/auth';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { useAuth } from '@/context/AuthContext';
import { PRODUCTION_SITE_URL } from '@/lib/constants';
import { auth } from '@/lib/firebase';

export default function LegacyGuestPage() {
  const { user, loading } = useAuth();
  const [pending, setPending] = useState(false);
  const [linked, setLinked] = useState(false);
  const [error, setError] = useState('');

  async function saveGuest(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (pending || !user?.isAnonymous || auth?.currentUser !== user) return;

    const fields = new FormData(event.currentTarget);
    const email = String(fields.get('email')).trim();
    const password = String(fields.get('password'));
    setPending(true);
    setError('');
    try {
      // Link on the original origin so Firebase keeps the guest UID and its saved scans.
      const result = await linkWithCredential(user, EmailAuthProvider.credential(email, password));
      if (result.user.uid !== user.uid) throw new Error('Unexpected account change');
      setLinked(true);
    } catch (error) {
      const code = (error as { code?: string }).code;
      setError(code === 'auth/email-already-in-use' || code === 'auth/credential-already-in-use'
        ? 'That email is already in use. Use another email to keep this guest account.'
        : 'Could not save this guest account. Check your email and password and try again.');
    } finally {
      setPending(false);
    }
  }

  return (
    <Card className="mx-auto my-12 max-w-md">
      <CardHeader>
        <CardTitle>Keep your guest account</CardTitle>
        <CardDescription>Open this page in the browser where you used EatInformed as a guest.</CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        {linked ? (
          <p role="status">Your guest account is linked. Sign in on the new site with the email and password you just set.</p>
        ) : loading ? (
          <p role="status">Checking for a guest session…</p>
        ) : user?.isAnonymous ? (
          <form onSubmit={saveGuest} className="space-y-4">
            <p className="text-sm">Add an email and password to sign in on the new site and keep your saved scans.</p>
            <div className="space-y-2">
              <Label htmlFor="guest-email">Email</Label>
              <Input id="guest-email" name="email" type="email" autoComplete="email" required />
            </div>
            <div className="space-y-2">
              <Label htmlFor="guest-password">Password</Label>
              <Input id="guest-password" name="password" type="password" autoComplete="new-password" minLength={6} required />
            </div>
            {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
            <Button type="submit" disabled={pending}>{pending ? 'Saving…' : 'Save guest account'}</Button>
          </form>
        ) : (
          <p>No guest session was found in this browser. If you already linked an email or Google account, sign in on the new site.</p>
        )}
        {!loading && (!user?.isAnonymous || linked) && (
          <a href={`${PRODUCTION_SITE_URL}/login`} className="text-primary underline">Sign in on the new site</a>
        )}
      </CardContent>
    </Card>
  );
}
