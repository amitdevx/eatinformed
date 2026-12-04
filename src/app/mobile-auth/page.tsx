import React from 'react';
import { ShieldCheck } from 'lucide-react';

// Browser mobile-auth popup flow is retired; current Android uses native Credential Manager (EI-151).
export default function MobileAuthPage() {
  return (
    <div className="min-h-screen bg-black text-white flex flex-col items-center justify-center p-6 text-center">
      <div className="w-full max-w-sm bg-zinc-900 border border-zinc-800 rounded-2xl p-8 flex flex-col items-center shadow-2xl">
        <div className="w-14 h-14 rounded-full bg-emerald-500/10 border border-emerald-500/20 flex items-center justify-center mb-5">
          <ShieldCheck className="w-7 h-7 text-emerald-400" />
        </div>
        <h1 className="text-xl font-bold tracking-tight mb-2">Browser Sign-In Retired</h1>
        <p className="text-sm text-zinc-400">
          Mobile Google Sign-In now happens directly inside the EatInformed Android app. Return to the app or update to the latest version to sign in.
        </p>
      </div>
    </div>
  );
}
