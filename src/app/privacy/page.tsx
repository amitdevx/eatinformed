'use client';

import { ShieldCheck, FileText, Lock, Database, ArrowLeft } from "lucide-react";
import { Button } from "@/components/ui/button";
import Link from "next/link";
import { cn } from "@/lib/utils";

export default function PrivacyPage() {
  return (
    <div className="min-h-screen bg-background pt-16 md:pt-24 pb-20">
      <div className="container mx-auto px-4 max-w-3xl">
        <Link href="/support" className="inline-flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground transition-colors mb-8">
          <ArrowLeft className="w-4 h-4" />
          Back to Support
        </Link>

        <div className="space-y-12">
          <div className="text-center space-y-4">
            <h1 className="text-4xl sm:text-5xl font-semibold text-foreground tracking-tight">
              Privacy Notice
            </h1>
            <p className="text-base text-muted-foreground max-w-md mx-auto">
              Last updated: December 2026. This notice explains how EatInformed handles your data when you use our food label analysis service.
            </p>
          </div>

          {/* Data Controller */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <FileText className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Data Controller</h2>
            </div>
            <p className="text-sm text-muted-foreground leading-relaxed">
              EatInformed is an open-source project maintained by <strong>amitdevx</strong> (GitHub: <a href="https://github.com/amitdevx" target="_blank" rel="noopener noreferrer" className="text-primary underline">@amitdevx</a>). The web application is deployed on Vercel; the Android application is distributed via GitHub Releases.
            </p>
          </section>

          {/* Data Collected */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <Database className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Data We Collect</h2>
            </div>
            <div className="space-y-3 text-sm text-muted-foreground">
              <div className="flex items-center gap-3">
                <div className="w-8 h-8 rounded-lg bg-primary/10 flex items-center justify-center text-primary text-xs font-medium">1</div>
                <p><strong>Label Images:</strong> Photos you upload or capture for food label analysis. These are sent to our AI analysis provider (NVIDIA NIM) for processing.</p>
              </div>
              <div className="flex items-center gap-3">
                <div className="w-8 h-8 rounded-lg bg-primary/10 flex items-center justify-center text-primary text-xs font-medium">2</div>
                <p><strong>Analysis Results:</strong> Extracted ingredients, nutrition facts, allergen statements, NOVA group, and health ratings. Stored under your account or guest session.</p>
              </div>
              <div className="flex items-center gap-3">
                <div className="w-8 h-8 rounded-lg bg-primary/10 flex items-center justify-center text-primary text-xs font-medium">3</div>
                <p><strong>Account Data:</strong> Email, display name, handle, allergy preferences, earned milestones, and allergy edit status (if you create an account). Custom profile avatar and banner photos selected in the mobile app are stored only on your device and are not synced to cloud profiles.</p>
              </div>
              <div className="flex items-center gap-3">
                <div className="w-8 h-8 rounded-lg bg-primary/10 flex items-center justify-center text-primary text-xs font-medium">4</div>
                <p><strong>Usage Metadata:</strong> Scan timestamps, quota usage, and device-level identifiers for guest sessions.</p>
              </div>
            </div>
          </section>

          {/* How Data Is Used */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <Lock className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">How We Use Your Data</h2>
            </div>
            <ul className="space-y-2 text-sm text-muted-foreground list-disc list-inside">
              <li>Process label images to extract readable text and estimate nutritional content.</li>
              <li>Store analysis results so you can review history across devices (for signed-in accounts).</li>
              <li>Apply your allergy preferences to flag potential matches in scanned labels.</li>
              <li>Enforce scan quotas per account/guest session.</li>
              <li>Improve analysis accuracy through aggregated, non-identifiable usage patterns.</li>
            </ul>
          </section>

          {/* Data Sharing */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <ShieldCheck className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Data Sharing &amp; Third Parties</h2>
            </div>
            <div className="space-y-3 text-sm text-muted-foreground">
              <p><strong>AI analysis provider:</strong> Label images are sent to the configured AI provider for OCR and nutrition analysis. The active deployment may use NVIDIA NIM. Provider processing and retention are governed by that provider&apos;s terms and privacy notice; review them before submitting an image. The app does not retain the submitted image in its scan history.</p>
              <p><strong>Firebase (Google):</strong> Authentication tokens, user profiles, and scan history are stored in Firebase Auth and Firestore. Google&apos;s privacy policy applies: <a href="https://policies.google.com/privacy" target="_blank" rel="noopener noreferrer" className="text-primary underline">Google Privacy Policy</a>.</p>
              <p><strong>No Advertising or Tracking:</strong> We do not sell your data, show ads, or use third-party analytics/tracking scripts.</p>
            </div>
          </section>

          {/* Data Retention & Deletion */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <FileText className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Retention &amp; Deletion</h2>
            </div>
            <div className="space-y-3 text-sm text-muted-foreground">
              <p><strong>Account Data:</strong> Profile and server scan records remain until deleted. Using Delete Account (in Android Settings → Account or on the web <Link href="/support#data-controls" className="text-primary underline">Support data controls</Link> section) blocks concurrent writes, deletes your profile, server scan history, operation records, and authentication artifacts, and removes the Firebase Auth user. Locally cached files and device settings may need to be cleared separately.</p>
              <p><strong>Guest Sessions:</strong> Local scan cache and preferences are tied to the guest UID. Clearing the guest profile in mobile Settings removes local data; server-side guest data requires deleting the active session via Delete Account before signing out.</p>
              <p><strong>Scan Images:</strong> Submitted images are processed by the configured provider and are not included in server scan history. Provider retention is controlled by the provider&apos;s current terms.</p>
              <p><strong>Mobile Backup Export:</strong> The ZIP backup contains the mobile device&apos;s local food data, including cached scans, allergy preferences, and earned milestones. It does not include all server records or profile data. Signed-in users can separately download server profile and scan data through the web account export endpoint.</p>
            </div>
          </section>

          {/* Your Rights */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <ShieldCheck className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Your Rights</h2>
            </div>
            <ul className="space-y-2 text-sm text-muted-foreground list-disc list-inside">
              <li><strong>Access:</strong> View your profile, scan history, and allergy preferences in the app.</li>
              <li><strong>Export:</strong> Export locally cached food data from the mobile app, or download the server profile and scan records through the web account export endpoint. These exports cover different data.</li>
              <li><strong>Rectification:</strong> Update your name, handle, allergy preferences, and profile photo in Settings.</li>
              <li><strong>Erasure:</strong> Delete your account (Settings → Account → Delete Account) to remove associated account data.</li>
              <li><strong>Objection/Restriction:</strong> Use the app as a guest without creating a named account.</li>
            </ul>
          </section>

          {/* Security */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <Lock className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Security</h2>
            </div>
            <ul className="space-y-2 text-sm text-muted-foreground list-disc list-inside">
              <li>All API traffic uses HTTPS; Firebase Auth tokens are short-lived and refreshed securely.</li>
              <li>Refresh tokens are stored for the legacy mobile bridge and require separate retention controls.</li>
              <li>Android app uses native Credential Manager for Google Sign-In; no WebView authentication.</li>
              <li>Guest sessions use anonymous Firebase Auth with account identifiers.</li>
            </ul>
          </section>

          {/* Children's Privacy */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <ShieldCheck className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Children&apos;s Privacy</h2>
            </div>
            <p className="text-sm text-muted-foreground">
              EatInformed is not directed at children under 13 (or the applicable age in your jurisdiction). We do not knowingly collect personal information from children. If you believe a child has provided personal data, please contact us to have it deleted.
            </p>
          </section>

          {/* Contact */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <FileText className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Contact Us</h2>
            </div>
            <p className="text-sm text-muted-foreground mb-4">
              For privacy questions, data requests, or to report a concern:
            </p>
            <div className="space-y-2 text-sm">
              <a href="mailto:support@eatinformed.com" className="text-primary underline hover:no-underline">support@eatinformed.com</a>
              <div className="text-muted-foreground">GitHub: <a href="https://github.com/amitdevx/eatinformed/issues" target="_blank" rel="noopener noreferrer" className="text-primary underline">github.com/amitdevx/eatinformed/issues</a></div>
            </div>
          </section>

          {/* Changes */}
          <section className="bg-card border border-border rounded-2xl p-6 shadow-sm">
            <div className="flex items-center gap-3 mb-4">
              <FileText className="w-5 h-5 text-primary" />
              <h2 className="text-xl font-semibold text-foreground">Changes to This Notice</h2>
            </div>
            <p className="text-sm text-muted-foreground">
              We may update this notice as features evolve. Material changes will be announced in the app and on GitHub. The &quot;Last updated&quot; date at the top reflects the latest revision.
            </p>
          </section>
        </div>
      </div>
    </div>
  );
}
