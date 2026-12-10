'use client';

import { AuthForm } from '@/components/features/AuthForm';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { useAuth } from '@/context/AuthContext';
import { Loader2 } from 'lucide-react';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';
import { EatInformedLogo } from '@/components/icons/EatInformedLogo';
import Link from 'next/link';
import { LEGACY_GUEST_RECOVERY_URL } from '@/lib/constants';

export default function LoginPage() {
  const { user, loading } = useAuth();
  const router = useRouter();
  const isInitialMount = useRef(true);
  const [deletion, setDeletion] = useState<string | null>(null);
  const [expired, setExpired] = useState(false);
  const [logoutPartial, setLogoutPartial] = useState(false);
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    setDeletion(params.get('deleted') === '1' ? 'complete' : params.get('deletion'));
    setExpired(params.get('expired') === '1');
    setLogoutPartial(params.get('logout_partial') === '1');
  }, []);

  // ponytail: only redirect if already authenticated on initial page load; never unmount AuthForm during active submission
  useEffect(() => {
    if (isInitialMount.current && !loading && user) {
      router.push('/check');
    }
    if (!loading) {
      isInitialMount.current = false;
    }
  }, [user, loading, router]);

  if (loading || (isInitialMount.current && user)) {
    return (
      <div className="flex min-h-[calc(100vh-5rem)] w-full items-center justify-center">
        <Loader2 className="h-12 w-12 animate-spin text-primary" />
      </div>
    );
  }

  return (
    <div className="flex min-h-[calc(100vh-5rem)] items-center justify-center py-12 px-4 relative z-10">
      <div className="w-full max-w-md">
        <div className="mb-6 flex justify-center">
          <Link href="/" className="flex flex-col items-center gap-2 group" aria-label="EatInformed Home">
            <EatInformedLogo width={36} height={36} />
            <h1 className="text-xl font-semibold tracking-tight text-foreground">EatInformed</h1>
          </Link>
        </div>
        
        <Card className="bg-card border-border shadow-sm rounded-3xl p-6 sm:p-8">
          <CardHeader className="text-center space-y-1.5 pb-6 pt-2">
            <CardTitle className="text-2xl font-semibold tracking-tight text-foreground">Welcome Back</CardTitle>
            <CardDescription className="text-xs text-muted-foreground">Sign in to your account to continue</CardDescription>
          </CardHeader>
          <CardContent className="p-0">
            {deletion === 'complete' && <p role="status" className="mb-4 text-sm">Your account has been permanently deleted.</p>}
            {deletion === 'pending' && (
              <p role="status" className="mb-4 text-sm">
                Account deletion is pending. <Link href="/support" className="underline">Resume deletion in Support</Link>.
              </p>
            )}
            {expired && <p role="status" className="mb-4 text-sm">Your session expired. Sign in again.</p>}
            {logoutPartial && (
              <p role="status" className="mb-4 text-sm text-amber-600 dark:text-amber-400">
                Signed out on this browser; server session cleanup could not finish because the server was unreachable.
              </p>
            )}

            <AuthForm initialTab="login" onAuthSuccess={() => router.push('/check')} />
            <p className="mt-4 text-center text-sm">
              <a href={LEGACY_GUEST_RECOVERY_URL} className="text-primary underline">Recover a guest account from the old site</a>
            </p>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}
