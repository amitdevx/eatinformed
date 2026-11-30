'use client';

import Link from "next/link";
import { Button } from "@/components/ui/button";
import { ArrowRight, ScanLine, Layers, ShieldCheck, Zap, History, Sparkles, CheckCircle2, AlertTriangle, Eye, Database } from "lucide-react";
import { motion } from "framer-motion";

const springTransition = { type: 'spring' as const, stiffness: 280, damping: 28 };

export default function ProductPage() {
  const capabilities = [
    {
      icon: ScanLine,
      title: "Optical Label Transcription",
      description: "Extracts readable ingredient, allergen and nutrition text from a clear food label photo. Missing or obscured text stays unknown."
    },
    {
      icon: Layers,
      title: "The NOVA Food Standard",
      description: "Estimates a NOVA group when the visible label contains enough information. Check the original package for context."
    },
    {
      icon: ShieldCheck,
      title: "Additive & Chemical Screening",
      description: "Highlights additives named in readable label text and lets you look up ingredient names and label codes in the reference catalogue."
    },
    {
      icon: Zap,
      title: "Structured Nutritional Panel",
      description: "Shows nutrition values found on the label with their stated basis, such as per serving or per 100 g. Unreadable values remain unknown."
    },
    {
      icon: History,
      title: "Private Scan History",
      description: "Keeps completed analyses under the account or guest session used for the scan. Android also keeps saved results on this device."
    },
    {
      icon: Sparkles,
      title: "Rating Estimate",
      description: "Shows a rating only when the analysis provides one. It is an estimate and does not establish that a product is safe."
    }
  ];

  return (
    <div className="min-h-screen bg-background pt-16 md:pt-24 pb-24">
      <main className="container mx-auto px-4 max-w-4xl text-center">
        {/* Hero Section */}
        <motion.div
          initial={{ opacity: 0, y: 12 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.5, ease: [0.16, 1, 0.3, 1] }}
          className="mb-16 space-y-4"
        >
          <span className="text-xs font-semibold uppercase tracking-wider text-primary">
            Product Tour
          </span>
          <h1 className="text-4xl sm:text-5xl md:text-6xl font-semibold text-foreground tracking-tight leading-tight">
            Food product analysis.
            <br />
            <span className="text-muted-foreground">Down to the fine print.</span>
          </h1>
          <p className="text-base text-muted-foreground max-w-lg mx-auto">
            EatInformed helps you read available label information and spot details to check on the original package.
          </p>
          <div className="flex justify-center pt-2">
            <Link href="/check">
              <Button size="lg" className="rounded-full bg-foreground hover:bg-foreground/90 text-background text-sm font-semibold px-7 py-3 transition-all active:scale-[0.98]">
                Start Scanning Labels
                <ArrowRight className="ml-2 h-4 w-4" />
              </Button>
            </Link>
          </div>
        </motion.div>

        {/* Capabilities Bento Grid */}
        <div className="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 gap-5 text-left mb-20">
          {capabilities.map((cap, i) => (
            <motion.div
              key={i}
              initial={{ opacity: 0, y: 16 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ delay: i * 0.06, duration: 0.5, ease: [0.16, 1, 0.3, 1] }}
              whileHover={{ y: -2 }}
              className="bg-card border border-border rounded-2xl p-6 flex flex-col justify-between hover:border-foreground/20 transition-all shadow-sm"
            >
              <div className="space-y-3">
                <div className="w-9 h-9 rounded-xl bg-muted flex items-center justify-center text-primary">
                  <cap.icon className="w-4 h-4" />
                </div>
                <h3 className="text-sm font-semibold text-foreground">{cap.title}</h3>
                <p className="text-xs text-muted-foreground leading-relaxed">{cap.description}</p>
              </div>
            </motion.div>
          ))}
        </div>

        {/* Detailed NOVA Processing Spectrum */}
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          transition={{ duration: 0.6 }}
          className="bg-card border border-border rounded-3xl p-8 sm:p-10 text-left mb-20 shadow-sm"
        >
          <h2 className="text-2xl font-semibold text-foreground tracking-tight mb-2">The NOVA Classification Standard</h2>
          <p className="text-xs sm:text-sm text-muted-foreground mb-8 leading-relaxed max-w-2xl">
            Unlike marketing claims like &quot;all natural&quot; or &quot;organic&quot;, the NOVA standard categorizes foods strictly by the extent and purpose of industrial processing.
          </p>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 text-xs">
            <div className="p-5 rounded-2xl border border-emerald-500/20 bg-emerald-500/5 space-y-1.5">
              <span className="font-semibold text-emerald-600 dark:text-emerald-400 text-sm block">Group 1: Whole Foods</span>
              <p className="text-foreground text-xs font-medium">Unprocessed or minimally processed</p>
              <p className="text-muted-foreground text-[11px] leading-relaxed">
                Whole grains, rolled oats, fresh fruit, plain milk, legumes, and seeds cleaned without added fats or salt.
              </p>
            </div>

            <div className="p-5 rounded-2xl border border-sky-500/20 bg-sky-500/5 space-y-1.5">
              <span className="font-semibold text-sky-600 dark:text-sky-400 text-sm block">Group 2: Culinary Bases</span>
              <p className="text-foreground text-xs font-medium">Processed culinary ingredients</p>
              <p className="text-muted-foreground text-[11px] leading-relaxed">
                Oils, butter, sugar, and salt derived from natural sources, used in home cooking to season Group 1 foods.
              </p>
            </div>

            <div className="p-5 rounded-2xl border border-amber-500/20 bg-amber-500/5 space-y-1.5">
              <span className="font-semibold text-amber-600 dark:text-amber-400 text-sm block">Group 3: Processed Foods</span>
              <p className="text-foreground text-xs font-medium">Simple processed foods</p>
              <p className="text-muted-foreground text-[11px] leading-relaxed">
                Canned vegetables in brine, simple cheeses, and freshly baked breads made with 2 to 3 basic ingredients.
              </p>
            </div>

            <div className="p-5 rounded-2xl border border-rose-500/20 bg-rose-500/5 space-y-1.5">
              <span className="font-semibold text-rose-600 dark:text-rose-400 text-sm block">Group 4: Ultra-Processed Foods</span>
              <p className="text-foreground text-xs font-medium">Industrial formulations (UPFs)</p>
              <p className="text-muted-foreground text-[11px] leading-relaxed">
                Packaged formulations containing industrial emulsifiers, artificial flavors, synthetic dyes, and flavor enhancers.
              </p>
            </div>
          </div>
        </motion.div>

        {/* Screening Criteria */}
        <motion.div
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          transition={{ duration: 0.6 }}
          className="bg-card border border-border rounded-3xl p-8 sm:p-10 text-left shadow-sm"
        >
          <h2 className="text-2xl font-semibold text-foreground tracking-tight mb-2">What EatInformed Screens For</h2>
          <p className="text-xs sm:text-sm text-muted-foreground mb-6 leading-relaxed">
            When label text is readable, the analysis may highlight ingredients such as these. It does not verify product safety or cross-contact:
          </p>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-5 text-left">
            <div className="space-y-2">
              <h4 className="text-sm font-semibold text-foreground">Emulsifiers & Gums</h4>
              <p className="text-xs text-muted-foreground leading-relaxed">
                Look for named emulsifiers and thickeners in the declared ingredient list.
              </p>
            </div>

            <div className="space-y-2">
              <h4 className="text-sm font-semibold text-foreground">Industrial Sweeteners</h4>
              <p className="text-xs text-muted-foreground leading-relaxed">
                Review the sweeteners declared on the package and the nutrition panel when available.
              </p>
            </div>

            <div className="space-y-2">
              <h4 className="text-sm font-semibold text-foreground">Preservatives & Dyes</h4>
              <p className="text-xs text-muted-foreground leading-relaxed">
                Check preservative and color names or codes against the label and reference catalogue.
              </p>
            </div>
          </div>
        </motion.div>
      </main>
    </div>
  );
}
