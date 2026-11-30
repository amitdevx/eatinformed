import Link from 'next/link';
import { ArrowLeft, FileText } from 'lucide-react';

export default function TermsPage() {
  return (
    <div className="min-h-screen bg-background pt-16 md:pt-24 pb-20">
      <div className="container mx-auto px-4 max-w-3xl">
        <div className="mb-8">
          <Link
            href="/"
            className="inline-flex items-center gap-2 text-xs font-medium text-muted-foreground hover:text-foreground transition-colors"
          >
            <ArrowLeft className="w-3.5 h-3.5" /> Back to Home
          </Link>
        </div>

        <div className="bg-card border border-border rounded-3xl p-8 sm:p-10 shadow-sm space-y-6">
          <div className="flex items-center gap-3 pb-4 border-b border-border">
            <div className="w-10 h-10 rounded-xl bg-primary/10 flex items-center justify-center text-primary">
              <FileText className="w-5 h-5" />
            </div>
            <div>
              <h1 className="text-2xl sm:text-3xl font-semibold text-foreground tracking-tight">Terms of Service</h1>
              <p className="text-xs text-muted-foreground mt-0.5">Last updated: November 2026</p>
            </div>
          </div>

          <section className="space-y-3">
            <h2 className="text-base font-semibold text-foreground">1. Informational & Educational Purpose Only</h2>
            <p className="text-xs sm:text-sm text-muted-foreground leading-relaxed">
              EatInformed provides optical character recognition and AI-assisted analysis of food packaging labels for general informational and educational purposes only. EatInformed is not a certified medical device and does not provide clinical medical, diagnosis, or treatment advice. Always consult a qualified medical professional or allergist for specific dietary needs or life-threatening food allergies.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-base font-semibold text-foreground">2. User Responsibilities & Food Safety</h2>
            <p className="text-xs sm:text-sm text-muted-foreground leading-relaxed">
              Packaging labels, ingredient formulas, and manufacturer declarations can change without notice. Cross-contact warnings and allergens may not always be visible or legible in user-submitted photos. You remain solely responsible for physically verifying food labels and ingredients before consumption.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-base font-semibold text-foreground">3. Fair Use & Account Quotas</h2>
            <p className="text-xs sm:text-sm text-muted-foreground leading-relaxed">
              EatInformed is offered free of charge. To ensure service availability for all users, fair-use rate limits and scan quotas apply to both authenticated accounts and guest sessions. Automated scraping, abuse, or attempts to bypass rate limits are prohibited.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-base font-semibold text-foreground">4. Privacy & Data Handling</h2>
            <p className="text-xs sm:text-sm text-muted-foreground leading-relaxed">
              Submitted label photos are sent to the analysis provider. Completed scan records and saved dietary preferences are associated with the account or guest session used. The Android app also stores saved results on this device. For questions about your data, contact us through the Support page.
            </p>
          </section>

          <section className="space-y-3">
            <h2 className="text-base font-semibold text-foreground">5. Open Source & Contact</h2>
            <p className="text-xs sm:text-sm text-muted-foreground leading-relaxed">
              EatInformed is open-source software licensed under the MIT License. Questions, feedback, or issue reports can be submitted through our GitHub repository or via our{' '}
              <Link href="/support" className="text-primary hover:underline font-medium">
                Support page
              </Link>.
            </p>
          </section>
        </div>
      </div>
    </div>
  );
}
