
"use client";

import { createContext, useCallback, useContext, useEffect, useRef, useState, ReactNode } from "react";
import { onAuthStateChanged, signOut, User as FirebaseUser } from "firebase/auth";
import { auth } from "@/lib/firebase";
import { useRouter } from 'next/navigation';

// Define the shape of your user profile data stored in Firestore
export interface UserProfile {
  uid: string;
  email: string;
  name: string;
  handle?: string;
  allergens?: string[];
  isAnonymous?: boolean;
}

interface AuthContextType {
  user: FirebaseUser | null;
  userProfile: UserProfile | null;
  loading: boolean;
  refreshProfile: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType>({
  user: null,
  userProfile: null,
  loading: true,
  refreshProfile: async () => {},
});

export const AuthProvider = ({ children }: { children: ReactNode }) => {
  const [user, setUser] = useState<FirebaseUser | null>(null);
  const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
  const [loading, setLoading] = useState(true);
  const authEvent = useRef({ generation: 0 });
  const router = useRouter();

  const loadProfileFor = useCallback(async (firebaseUser: FirebaseUser): Promise<boolean> => {
    const event = authEvent.current.generation;
    const isCurrent = () => event === authEvent.current.generation && auth?.currentUser === firebaseUser;
    try {
      const response = await fetch('/api/profile', {
        headers: { Authorization: `Bearer ${await firebaseUser.getIdToken()}` },
      });
      const result = await response.json().catch(() => ({}));
      if (!isCurrent()) return false;
      if (response.status === 401 || (response.status === 409 && result?.code === 'account_deleting')) {
        router.replace(result?.code === 'account_deleting' ? '/login?deletion=pending' : '/login?expired=1');
        const teardownEvent = authEvent.current.generation;
        if (auth) await signOut(auth);
        if (!auth?.currentUser && authEvent.current.generation <= teardownEvent + 1) {
          await fetch('/api/auth/logout', { method: 'POST' }).catch(() => {});
        }
        return false;
      }
      if (response.ok) {
        const allergens = Array.isArray(result.profile?.allergens)
          ? result.profile.allergens.filter((item: unknown): item is string => typeof item === 'string')
          : [];
        setUserProfile({
          ...result.profile,
          uid: firebaseUser.uid,
          email: firebaseUser.email || '',
          name: result.profile?.name || firebaseUser.displayName || (firebaseUser.isAnonymous ? 'Shopper' : 'Member'),
          allergens,
        });
      }
      return true;
    } catch {
      return isCurrent();
    }
  }, [router]);

  const refreshProfile = useCallback(async () => {
    if (!user) return;
    await loadProfileFor(user);
  }, [user, loadProfileFor]);

  // ponytail: subscribe once on mount; never re-bind listener on user change
  useEffect(() => {
    if (!auth) {
      setLoading(false);
      setUser(null);
      setUserProfile(null);
      return;
    }

    const firebaseAuth = auth;
    const events = authEvent.current;
    let active = true;
    const unsubscribe = onAuthStateChanged(firebaseAuth, async (firebaseUser) => {
      const currentEvent = ++authEvent.current.generation;
      setLoading(true);
      if (firebaseUser) {
        setUserProfile(null);
        setUser(null);
        const stillValid = await loadProfileFor(firebaseUser);
        if (active && currentEvent === authEvent.current.generation) {
          setUser(stillValid ? firebaseUser : null);
          if (!stillValid) setUserProfile(null);
        }
      } else {
        setUser(null);
        setUserProfile(null);
      }
      if (active && currentEvent === authEvent.current.generation) setLoading(false);
    });

    return () => {
      active = false;
      events.generation++;
      unsubscribe();
    };
  }, [loadProfileFor]);

  return (
    <AuthContext.Provider value={{ user, userProfile, loading, refreshProfile }}>
      {children}
    </AuthContext.Provider>
  );
};

export const useAuth = () => useContext(AuthContext);
