
'use client';

import { useState } from 'react';
import type { FirebaseError } from 'firebase/app';
import {
  createUserWithEmailAndPassword,
  EmailAuthProvider, linkWithCredential, linkWithPopup,
  signInWithEmailAndPassword,
  sendPasswordResetEmail,
  signInWithPopup,
  signInWithCredential,
  signInAnonymously,
  signOut,
  GoogleAuthProvider,
  setPersistence,
  browserLocalPersistence
} from 'firebase/auth';
import { auth } from '@/lib/firebase';
import { createUserProfileDocument } from '@/utils/authActions';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { useToast } from '@/hooks/use-toast';
import { AlertCircle, Loader2 } from 'lucide-react';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';

const GoogleIcon = (props: React.SVGProps<SVGSVGElement>) => (
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="24px" height="24px" {...props}>
        <path fill="#FFC107" d="M43.611,20.083H42V20H24v8h11.303c-1.649,4.657-6.08,8-11.303,8c-6.627,0-12-5.373-12-12s5.373-12,12-12c3.059,0,5.842,1.154,7.961,3.039l5.657-5.657C34.046,6.053,29.268,4,24,4C12.955,4,4,12.955,4,24s8.955,20,20,20s20-8.955,20-20C44,22.659,43.862,21.35,43.611,20.083z"/>
        <path fill="#FF3D00" d="M6.306,14.691l6.571,4.819C14.655,15.108,18.961,12,24,12c3.059,0,5.842,1.154,7.961,3.039l5.657-5.657C34.046,6.053,29.268,4,24,4C16.318,4,9.656,8.337,6.306,14.691z"/>
        <path fill="#4CAF50" d="M24,44c5.166,0,9.86-1.977,13.409-5.192l-6.19-5.238C29.211,35.091,26.715,36,24,36c-5.222,0-9.619-3.317-11.283-7.946l-6.522,5.025C9.505,39.556,16.227,44,24,44z"/>
        <path fill="#1976D2" d="M43.611,20.083H42V20H24v8h11.303c-0.792,2.237-2.231,4.166-4.087,5.574l6.19,5.238C39.901,35.636,44,29.8,44,24C44,22.659,43.862,21.35,43.611,20.083z"/>
    </svg>
);

interface AuthFormProps {
    onAuthSuccess: () => void;
    initialTab?: 'login' | 'signup';
}

// ponytail: human-readable error messages without raw Firebase internal codes
function formatAuthError(err: unknown): string {
  if (!err) return '';
  const code = (err as any)?.code || '';
  if (code === 'auth/popup-closed-by-user' || code === 'auth/cancelled-popup-request') {
    return '';
  }
  if (code === 'auth/invalid-credential' || code === 'auth/wrong-password' || code === 'auth/user-not-found') {
    return 'Invalid email or password. Please check your credentials and try again.';
  }
  if (code === 'auth/email-already-in-use') {
    return 'An account with this email already exists. Please log in instead.';
  }
  if (code === 'auth/weak-password') {
    return 'Password must be at least 6 characters.';
  }
  if (code === 'auth/invalid-email') {
    return 'Please enter a valid email address.';
  }
  if (code === 'auth/too-many-requests') {
    return 'Too many attempts. Please wait a moment and try again.';
  }
  const rawMsg = err instanceof Error ? err.message : String(err);
  return rawMsg.replace(/^Firebase:\s*(Error\s*)?\(auth\/[^)]+\)\.?\s*/i, '').trim() || 'Authentication failed. Please try again.';
}

export function AuthForm({ onAuthSuccess, initialTab = 'login' }: AuthFormProps) {
  const { toast } = useToast();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [isProcessing, setIsProcessing] = useState(false);
  const [activeTab, setActiveTab] = useState(initialTab);
  const [resetNotice, setResetNotice] = useState<string | null>(null);

  const handleAuthSuccess = async (idToken: string) => {
    const response = await fetch('/api/auth/login', {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ idToken }),
    });
    const result = await response.json().catch(() => ({}));
    if (!response.ok) {
      if (auth) await signOut(auth).catch(() => {});
      throw new Error(result.error || 'Could not establish your server session. Please try again.');
    }
    onAuthSuccess();
  };

  const handleAuthAction = async (action: 'signUp' | 'signIn') => {
    if (!auth) {
      setError("Firebase is not configured. Please check your environment variables.");
      return;
    }
    const priorGuestUid = auth.currentUser?.isAnonymous ? auth.currentUser.uid : null;
    setIsProcessing(true);
    setError(null);
    try {
      // Set persistence to 'local' to survive browser restarts
      await setPersistence(auth, browserLocalPersistence);

      const userCredential = action === 'signUp'
        ? auth.currentUser?.isAnonymous ? await linkWithCredential(auth.currentUser, EmailAuthProvider.credential(email, password)) : await createUserWithEmailAndPassword(auth, email, password)
        : await signInWithEmailAndPassword(auth, email, password);

      try {
        await createUserProfileDocument(userCredential.user);
        const idToken = await userCredential.user.getIdToken();
        await handleAuthSuccess(idToken);
      } catch (sessionErr) {
        await signOut(auth).catch(() => {});
        throw sessionErr;
      }

      const switchedFromGuest = priorGuestUid !== null && userCredential.user.uid !== priorGuestUid;
      toast({
        title: action === 'signUp' ? 'Account Created!' : 'Signed In!',
        description: switchedFromGuest
          ? 'Signed into your member account. Previous guest scans stay under the guest ID.'
          : 'You have been successfully logged in.',
      });
    } catch (err) {
      const msg = formatAuthError(err);
      if (msg) setError(msg);
    } finally {
      setIsProcessing(false);
    }
  };

  const handleGoogleSignIn = async () => {
    if (!auth) {
      setError("Firebase is not configured. Please check your environment variables.");
      return;
    }
    const priorGuestUid = auth.currentUser?.isAnonymous ? auth.currentUser.uid : null;
    setIsProcessing(true);
    setError(null);
    try {
      const provider = new GoogleAuthProvider();
      // Set persistence to 'local' to survive browser restarts
      await setPersistence(auth, browserLocalPersistence);
      let result;
      let switchedFromGuest = false;
      if (auth.currentUser?.isAnonymous) {
        try {
          result = await linkWithPopup(auth.currentUser, provider);
        } catch (error) {
          const code = (error as { code?: string }).code;
          if (code !== 'auth/credential-already-in-use') throw error;
          const credential = GoogleAuthProvider.credentialFromError(error as FirebaseError);
          if (!credential) throw error;
          // The selected Google identity already owns a member account. Sign in to
          // that account; the anonymous account's data remains under its own UID (UF-034).
          result = await signInWithCredential(auth, credential);
          switchedFromGuest = priorGuestUid !== null && result.user.uid !== priorGuestUid;
        }
      } else {
        result = await signInWithPopup(auth, provider);
      }

      try {
        await createUserProfileDocument(result.user);
        const idToken = await result.user.getIdToken();
        await handleAuthSuccess(idToken);
      } catch (sessionErr) {
        await signOut(auth).catch(() => {});
        throw sessionErr;
      }

      toast({
        title: 'Signed In with Google!',
        description: switchedFromGuest
          ? 'Signed into your existing Google account. Any previous guest scans stay separate under the guest session.'
          : 'You have been successfully logged in.',
      });
    } catch (err) {
      const msg = formatAuthError(err);
      if (msg) setError(msg);
    } finally {
      setIsProcessing(false);
    }
  };

  const handleAnonymousSignIn = async () => {
    setIsProcessing(true);
    setError(null);
    try {
      if (!auth) throw new Error('Authentication is unavailable.');
      await setPersistence(auth, browserLocalPersistence);
      const result = auth.currentUser?.isAnonymous ? { user: auth.currentUser } : await signInAnonymously(auth);
      await handleAuthSuccess(await result.user.getIdToken());
    } catch (err) {
      const msg = formatAuthError(err);
      if (msg) setError(msg);
    } finally {
      setIsProcessing(false);
    }
  };

  const handlePasswordReset = async () => {
    if (!auth || !email.trim()) {
      setError('Enter your account email first.');
      return;
    }
    setIsProcessing(true);
    setError(null);
    setResetNotice(null);
    try {
      await sendPasswordResetEmail(auth, email.trim());
      setResetNotice('If an account uses this email, a password reset message has been sent.');
    } catch (err) {
      const msg = formatAuthError(err);
      if (msg) setError(msg);
    } finally {
      setIsProcessing(false);
    }
  };

  return (
    // ponytail: type-safe tab switch without widening state
    <Tabs value={activeTab} onValueChange={(val) => setActiveTab(val as 'login' | 'signup')} className="w-full">
        <TabsList className="grid w-full grid-cols-2">
            <TabsTrigger value="login">Login</TabsTrigger>
            <TabsTrigger value="signup">Sign Up</TabsTrigger>
        </TabsList>

        <div className="space-y-4 pt-6">
            <div className="grid grid-cols-1 gap-3">
            <Button
              variant="outline"
              onClick={handleGoogleSignIn}
              disabled={isProcessing}
              className="w-full border-border hover:bg-muted text-foreground transition-colors justify-center font-medium"
            >
                {isProcessing ? (
                    <Loader2 className="h-4 w-4 animate-spin" />
                ) : (
                    <GoogleIcon className="h-4 w-4" />
                )}
                <span>Continue with Google</span>
            </Button>
            
            <Button 
              variant="outline" 
              className="w-full border-dashed border-border hover:bg-muted text-foreground transition-colors justify-center font-medium"
              onClick={handleAnonymousSignIn} 
              disabled={isProcessing}
            >
              {isProcessing ? (
                <Loader2 className="h-4 w-4 animate-spin" />
              ) : (
                <span className="text-xs sm:text-sm font-medium text-foreground">Continue as Guest</span>
              )}
            </Button>
            </div>
            <div className="relative my-2">
            <div className="absolute inset-0 flex items-center">
                <span className="w-full border-t border-border" />
            </div>
            <div className="relative flex justify-center text-[10px] uppercase tracking-wider">
                <span className="bg-card px-3 text-muted-foreground">Or continue with</span>
            </div>
            </div>

            <div className="space-y-4">
                <div className="space-y-2">
                <Label htmlFor="email-auth">Email</Label>
                <Input id="email-auth" type="email" placeholder="m@example.com" value={email} onChange={(e) => { setEmail(e.target.value); setResetNotice(null); }} disabled={isProcessing} />
                </div>
                <div className="space-y-2">
                <Label htmlFor="password-auth">Password</Label>
                <Input id="password-auth" type="password" value={password} onChange={(e) => setPassword(e.target.value)} disabled={isProcessing} />
                {activeTab === 'login' && (
                  <button type="button" onClick={handlePasswordReset} disabled={isProcessing} className="text-xs text-primary underline underline-offset-4 disabled:opacity-50">
                    Send password reset email
                  </button>
                )}
                </div>
            </div>
        </div>

        {error && (
            <Alert variant="destructive" className="mt-4">
            <AlertCircle className="h-4 w-4" />
            <AlertTitle>Authentication Error</AlertTitle>
            <AlertDescription>{error}</AlertDescription>
            </Alert>
        )}
        {resetNotice && <p role="status" className="mt-4 text-sm text-muted-foreground">{resetNotice}</p>}

        <div className="mt-6">
            {activeTab === 'login' ? (
                <Button className="w-full" onClick={() => handleAuthAction('signIn')} disabled={isProcessing}>
                    {isProcessing && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
                    Sign In
                </Button>
            ) : (
                <Button className="w-full" onClick={() => handleAuthAction('signUp')} disabled={isProcessing}>
                    {isProcessing && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
                    Create Account
                </Button>
            )}
        </div>
    </Tabs>
  );
}
