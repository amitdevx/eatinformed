'use client';

import { useEffect, useState } from "react";
import { HelpCircle, Github, FileCode, ChevronDown, ShieldCheck, Download, Trash2, Plus, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { motion, AnimatePresence } from "framer-motion";
import { cn } from "@/lib/utils";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { auth } from "@/lib/firebase";
import { useAuth } from "@/context/AuthContext";
import { terminateWebSession } from "@/utils/authActions";

const COMMON_ALLERGENS = [
  'Milk', 'Eggs', 'Peanuts', 'Tree Nuts', 'Wheat', 'Soy',
  'Fish', 'Shellfish', 'Sesame', 'Gluten', 'Sulfites', 'Mustard', 'Celery',
];

const faqs = [
  {
    q: "How does food label extraction work?",
    a: "Upload a clear food label photo. The analysis extracts readable ingredient and nutrition information and may identify declared allergen text. Values that cannot be read stay unknown; always check the package."
  },
  {
    q: "What is the NOVA classification standard?",
    a: "NOVA groups foods by the extent and purpose of processing. EatInformed may provide a model-estimated group when the label contains enough readable information. This estimate is not an authoritative product classification."
  },
  {
    q: "Is my personal food scan data private?",
    a: "Completed scans are stored under the account or guest session used for analysis. The Android app also keeps saved results on this device. Submitted label images are sent to the analysis provider."
  },
  {
    q: "Is EatInformed completely free to use?",
    a: "Yes. EatInformed is 100% free with no subscription tiers, no paywalls, and no third-party advertisements."
  },
  {
    q: "Can I use EatInformed on my Android phone?",
    a: "Yes. In addition to the web application, we provide a native Android application built with Flutter that supports camera label framing, gallery selection, and Food Passport scan history."
  }
];

const deletionStorageKey = 'eatinformed.pendingAccountDeletion';

export default function SupportPage() {
  const { user, userProfile, refreshProfile } = useAuth();
  const router = useRouter();
  const [openIndex, setOpenIndex] = useState<number | null>(0);
  const [accountActionBusy, setAccountActionBusy] = useState<'export' | 'delete' | 'allergens' | null>(null);
  const [accountMessage, setAccountMessage] = useState<string | null>(null);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [pendingDeletionReceipt, setPendingDeletionReceipt] = useState<{ uid: string; receipt: string } | null>(null);
  const [allergensDraft, setAllergensDraft] = useState<string[]>([]);
  const [customAllergen, setCustomAllergen] = useState('');
  const [allergenStatus, setAllergenStatus] = useState<string | null>(null);

  useEffect(() => {
    setAllergensDraft(Array.isArray(userProfile?.allergens) ? userProfile.allergens : []);
  }, [user?.uid, userProfile?.allergens]);

  useEffect(() => {
    try {
      const saved = JSON.parse(localStorage.getItem(deletionStorageKey) ?? 'null');
      if (typeof saved?.uid === 'string' && typeof saved?.receipt === 'string') {
        setPendingDeletionReceipt(saved);
      }
    } catch {
      setAccountMessage('Could not read the saved account deletion receipt.');
    }
  }, []);

  const toggleAllergen = (name: string) => {
    const lower = name.toLowerCase();
    setAllergenStatus(null);
    setAllergensDraft(prev => {
      if (prev.some(item => item.toLowerCase() === lower)) {
        return prev.filter(item => item.toLowerCase() !== lower);
      }
      if (prev.length >= 20) {
        setAllergenStatus('Maximum 20 allergens allowed.');
        return prev;
      }
      return [...prev, name];
    });
  };

  const addCustomAllergen = () => {
    const trimmed = customAllergen.trim();
    if (!trimmed) return;
    if (trimmed.length > 40) {
      setAllergenStatus('Max 40 characters per allergen.');
      return;
    }
    if (allergensDraft.length >= 20) {
      setAllergenStatus('Maximum 20 allergens allowed.');
      return;
    }
    if (allergensDraft.some(item => item.toLowerCase() === trimmed.toLowerCase())) {
      setAllergenStatus('Allergen already added.');
      return;
    }
    setAllergenStatus(null);
    setAllergensDraft(prev => [...prev, trimmed]);
    setCustomAllergen('');
  };

  const handleSaveAllergens = async () => {
    if (!user || accountActionBusy) return;
    setAccountActionBusy('allergens');
    setAllergenStatus(null);
    try {
      const token = await user.getIdToken();
      const resp = await fetch('/api/profile', {
        method: 'PATCH',
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ allergens: allergensDraft }),
      });
      const body = await resp.json().catch(() => ({}));
      if (!resp.ok) throw new Error(body.error || 'Could not save allergen preferences.');
      await refreshProfile();
      setAllergenStatus('Allergen preferences saved for future label scans.');
    } catch (err) {
      setAllergenStatus(err instanceof Error ? err.message : 'Could not save allergen preferences.');
    } finally {
      setAccountActionBusy(null);
    }
  };

  const handleExportAccountData = async () => {
    if (!user || accountActionBusy) return;
    setAccountActionBusy('export');
    setAccountMessage(null);
    try {
      const token = await user.getIdToken();
      let historyEpoch: number | undefined;
      let historyCursor: string | null = null;
      let operationsCursor: string | null = null;
      let historyDone = false;
      let operationsDone = false;
      let latestMeta: Record<string, unknown> = {};
      const seenHistoryIds = new Set<string>();
      const seenOperationIds = new Set<string>();
      const allHistory: Array<Record<string, unknown>> = [];
      const allOperations: Array<Record<string, unknown>> = [];
      for (let page = 0; page < 200; page++) {
        const params = new URLSearchParams();
        if (historyEpoch !== undefined) params.set('historyEpoch', String(historyEpoch));
        if (historyCursor) params.set('historyCursor', historyCursor);
        if (operationsCursor) params.set('operationsCursor', operationsCursor);
        if (historyDone) params.set('historyDone', 'true');
        if (operationsDone) params.set('operationsDone', 'true');
        const query = params.toString();
        const resp = await fetch(`/api/profile${query ? `?${query}` : ''}`, {
          method: 'POST',
          headers: { Authorization: `Bearer ${token}` },
        });
        if (!resp.ok) {
          const body = await resp.json().catch(() => ({}));
          throw new Error(body.error || 'Could not export your server data.');
        }
        const data = await resp.json();
        historyEpoch = typeof data.historyEpoch === 'number' ? data.historyEpoch : historyEpoch;
        latestMeta = {
          profile: data.profile || {},
          mediaStoragePolicy: data.mediaStoragePolicy,
          retentionPolicy: data.retentionPolicy,
          exportedAt: data.exportedAt,
          version: data.version,
        };
        if (Array.isArray(data.history)) {
          for (const row of data.history as Array<Record<string, unknown>>) {
            const rowId = typeof row?.id === 'string' ? row.id : '';
            if (!rowId || !seenHistoryIds.has(rowId)) {
              if (rowId) seenHistoryIds.add(rowId);
              allHistory.push(row);
            }
          }
        }
        if (Array.isArray(data.operations)) {
          for (const row of data.operations as Array<Record<string, unknown>>) {
            const rowId = typeof row?.id === 'string' ? row.id : '';
            if (!rowId || !seenOperationIds.has(rowId)) {
              if (rowId) seenOperationIds.add(rowId);
              allOperations.push(row);
            }
          }
        }
        historyCursor = typeof data.nextHistoryCursor === 'string' ? data.nextHistoryCursor : null;
        operationsCursor = typeof data.nextOperationsCursor === 'string' ? data.nextOperationsCursor : null;
        if (!historyCursor) historyDone = true;
        if (!operationsCursor) operationsDone = true;
        if (historyDone && operationsDone) break;
      }
      if (auth?.currentUser !== user) throw new Error('Your account changed. Restart the export.');
      const completeExport = { ...latestMeta, history: allHistory, operations: allOperations, truncated: !(historyDone && operationsDone) };
      const blob = new Blob([JSON.stringify(completeExport, null, 2)], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const anchor = document.createElement('a');
      anchor.href = url;
      anchor.download = `eatinformed-account-export-${Date.now()}.json`;
      anchor.click();
      URL.revokeObjectURL(url);
      setAccountMessage(
        !(historyDone && operationsDone)
          ? `Exported ${allHistory.length} scans and ${allOperations.length} operations (partial limit reached).`
          : `Account data export downloaded (${allHistory.length} scans, ${allOperations.length} operations).`,
      );
    } catch (err) {
      setAccountMessage(err instanceof Error ? err.message : 'Could not export your server data.');
    } finally {
      setAccountActionBusy(null);
    }
  };

  const handleDeleteAccount = async () => {
    if ((!user && !pendingDeletionReceipt) || accountActionBusy) return;
    setAccountActionBusy('delete');
    setAccountMessage(null);
    try {
      const saved = pendingDeletionReceipt;
      const target = saved ?? (user && {
        uid: user.uid,
        receipt: crypto.randomUUID().replaceAll('-', ''),
      });
      if (!target) return;
      const send = (headers: Record<string, string>) => fetch('/api/profile', { method: 'DELETE', headers });
      let response = saved ? await send({
        'X-Deletion-Uid': target.uid,
        'X-Deletion-Receipt': target.receipt,
      }) : null;
      let body = response ? await response.json() : {};
      if (!response || (body.code === 'invalid_deletion_receipt' && user?.uid === target.uid)) {
        if (user?.uid !== target.uid) throw new Error('Sign in to the account selected for deletion.');
        const token = await user.getIdToken();
        localStorage.setItem(deletionStorageKey, JSON.stringify(target));
        setPendingDeletionReceipt(target);
        response = await send({
          Authorization: `Bearer ${token}`,
          'X-Deletion-Key': target.receipt,
          'X-Deletion-Uid': target.uid,
        });
        body = await response.json();
      }
      if (!response.ok) {
        if (body.code === 'deletion_incomplete' && auth?.currentUser?.uid === target.uid) {
          await terminateWebSession(auth);
          router.replace('/login?deletion=pending');
        }
        if (body.code === 'recent_login_required') {
          localStorage.removeItem(deletionStorageKey);
          setPendingDeletionReceipt(null);
          setConfirmDelete(false);
          throw new Error('Sign out and sign back in before deleting your account.');
        }
        throw new Error(body.error || 'Could not delete account.');
      }
      if (body.uid !== target.uid) throw new Error('Deletion response did not match the selected account.');
      if (auth?.currentUser?.uid === target.uid || !auth?.currentUser) {
        await terminateWebSession(auth);
        router.replace('/login?deleted=1');
      }
      localStorage.removeItem(deletionStorageKey);
      setPendingDeletionReceipt(null);
      setConfirmDelete(false);
      setAccountMessage('Your server account and scan history have been deleted.');
    } catch (err) {
      setAccountMessage(err instanceof Error ? err.message : 'Could not delete account.');
    } finally {
      setAccountActionBusy(null);
    }
  };

  return (
    <div className="min-h-screen bg-background pt-16 md:pt-24 pb-20">
      <div className="container mx-auto px-4 max-w-3xl text-center">
        <motion.div
          initial={{ opacity: 0, y: 12 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.5, ease: [0.16, 1, 0.3, 1] }}
          className="space-y-3 mb-14"
        >
          <h1 className="text-4xl sm:text-5xl font-semibold text-foreground tracking-tight">
            Support & Community
          </h1>
          <p className="text-base text-muted-foreground max-w-md mx-auto">
            Find answers to common questions or reach out to our open-source contributors on GitHub.
          </p>
        </motion.div>

        {/* Real community support channels */}
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-5 mb-14 text-left">
          <div className="bg-card border border-border rounded-2xl p-6 flex flex-col justify-between shadow-sm">
            <div className="space-y-3">
              <div className="w-10 h-10 rounded-xl bg-muted flex items-center justify-center text-foreground">
                <Github className="w-5 h-5" />
              </div>
              <h3 className="text-base font-semibold text-foreground">GitHub Issues</h3>
              <p className="text-xs text-muted-foreground leading-relaxed">
                Report a scanning error, suggest improvements for specific food categories, or track our roadmap.
              </p>
            </div>
            <div className="pt-5">
              <a
                href="https://github.com/amitdevx/eatinformed/issues"
                target="_blank"
                rel="noreferrer"
                className="w-full inline-block"
              >
                <Button variant="outline" className="w-full rounded-full text-xs font-semibold">
                  Open an Issue on GitHub
                </Button>
              </a>
            </div>
          </div>

          <div className="bg-card border border-border rounded-2xl p-6 flex flex-col justify-between shadow-sm">
            <div className="space-y-3">
              <div className="w-10 h-10 rounded-xl bg-muted flex items-center justify-center text-foreground">
                <FileCode className="w-5 h-5" />
              </div>
              <h3 className="text-base font-semibold text-foreground">Open Source Codebase</h3>
              <p className="text-xs text-muted-foreground leading-relaxed">
                Inspect the vision parsing prompts, check our benchmarks, or run the Next.js server locally.
              </p>
            </div>
            <div className="pt-5">
              <a
                href="https://github.com/amitdevx/eatinformed"
                target="_blank"
                rel="noreferrer"
                className="w-full inline-block"
              >
                <Button variant="outline" className="w-full rounded-full text-xs font-semibold">
                  View Repository
                </Button>
              </a>
            </div>
          </div>
        </div>

        {/* Apple Style Smooth Accordion FAQ */}
        <div className="text-left space-y-3">
          <div className="flex items-center gap-2 mb-4 px-1">
            <HelpCircle className="w-4 h-4 text-primary" />
            <h2 className="text-lg font-semibold text-foreground tracking-tight">Frequently Asked Questions</h2>
          </div>

          {faqs.map((faq, idx) => {
            const isOpen = openIndex === idx;
            return (
              <div
                key={idx}
                className={cn(
                  "border rounded-2xl bg-card transition-colors overflow-hidden",
                  isOpen ? "border-foreground/20 shadow-sm" : "border-border"
                )}
              >
                <button
                  type="button"
                  aria-expanded={isOpen}
                  aria-controls={`faq-answer-${idx}`}
                  onClick={() => setOpenIndex(isOpen ? null : idx)}
                  className="w-full flex items-center justify-between p-5 text-left transition-colors"
                >
                  <span className="text-sm font-semibold text-foreground pr-4">{faq.q}</span>
                  <ChevronDown
                    className={cn(
                      "w-4 h-4 text-muted-foreground shrink-0 transition-transform duration-200",
                      isOpen && "rotate-180 text-foreground"
                    )}
                  />
                </button>
                <AnimatePresence initial={false}>
                  {isOpen && (
                    <motion.div
                      initial={{ height: 0, opacity: 0 }}
                      animate={{ height: "auto", opacity: 1 }}
                      exit={{ height: 0, opacity: 0 }}
                      transition={{ type: "spring", stiffness: 350, damping: 30 }}
                      className="overflow-hidden"
                    >
                      <div
                        id={`faq-answer-${idx}`}
                        className="px-5 pb-5 pt-1 text-xs text-muted-foreground leading-relaxed border-t border-border/50"
                      >
                        {faq.a}
                      </div>
                    </motion.div>
                  )}
                </AnimatePresence>
              </div>
            );
          })}
        </div>

        {/* Privacy summary */}
        <div id="privacy" className="text-left mt-12 bg-card border border-border rounded-2xl p-6 shadow-sm">
          <div className="flex items-center gap-2 mb-3">
            <ShieldCheck className="w-5 h-5 text-primary" />
            <h2 className="text-lg font-semibold text-foreground tracking-tight">Privacy summary</h2>
          </div>
          <div className="text-xs text-muted-foreground space-y-3 leading-relaxed">
            <p>
              Completed scan results are stored under the account or guest session used for analysis. The Android app also caches saved results on this device by account. Label photos are sent to the analysis service; review the <Link href="/privacy" className="text-primary underline">privacy notice</Link> for handling and retention details.
            </p>
            <p>
              The scan service processes images to extract available label information and estimate food properties. Check the original package for allergens and cross-contact. Use the web controls below or Android Settings → Account to export or delete your server data, or <a href="mailto:support@eatinformed.com" className="text-primary underline">contact support</a>. See the <Link href="/privacy" className="text-primary underline">privacy notice</Link> for data handling details.
            </p>
          </div>
        </div>

        {/* Account Data Controls (EI-156) */}
        <div id="data-controls" className="text-left mt-6 bg-card border border-border rounded-2xl p-6 shadow-sm">
          <div className="flex items-center gap-2 mb-2">
            <ShieldCheck className="w-5 h-5 text-primary" />
            <h2 className="text-lg font-semibold text-foreground tracking-tight">Account Data Controls</h2>
          </div>
          <p className="text-xs text-muted-foreground leading-relaxed mb-4">
            {user
              ? `Signed in${user.email ? ` as ${user.email}` : ' as guest'}. Manage allergen preferences, export your server profile and scan records, or permanently delete your server account and scan history.`
              : 'Sign in on the web app to manage allergens, export your data, or permanently delete your server account from this page.'}
          </p>
          {user && (
            <div className="mb-6 pb-5 border-b border-border space-y-3">
              <div className="flex items-center justify-between gap-2">
                <h3 className="text-sm font-semibold text-foreground">Saved Allergen Preferences</h3>
                <span className="text-[11px] text-muted-foreground">{allergensDraft.length}/20 active</span>
              </div>
              <p className="text-[11px] text-muted-foreground">
                Synced to your server profile for web and Android scans. Device photos and manual notes remain local to each device.
              </p>
              <div className="flex flex-wrap gap-1.5">
                {COMMON_ALLERGENS.map(name => {
                  const active = allergensDraft.some(a => a.toLowerCase() === name.toLowerCase());
                  return (
                    <Button
                      key={name}
                      type="button"
                      size="sm"
                      variant={active ? 'default' : 'outline'}
                      disabled={accountActionBusy !== null}
                      onClick={() => toggleAllergen(name)}
                      className="rounded-full h-7 text-xs px-3"
                    >
                      {name}
                    </Button>
                  );
                })}
              </div>
              <div className="flex gap-2 max-w-md">
                <Input
                  value={customAllergen}
                  onChange={e => setCustomAllergen(e.target.value)}
                  onKeyDown={e => { if (e.key === 'Enter') { e.preventDefault(); addCustomAllergen(); } }}
                  placeholder="Add custom allergen (e.g. Corn)"
                  aria-label="Custom allergen"
                  maxLength={40}
                  disabled={accountActionBusy !== null}
                />
                <Button type="button" variant="outline" size="sm" onClick={addCustomAllergen} disabled={accountActionBusy !== null} className="shrink-0">
                  <Plus className="w-3.5 h-3.5 mr-1" /> Add
                </Button>
              </div>
              {allergensDraft.length > 0 && (
                <div className="flex flex-wrap gap-1.5">
                  {allergensDraft.map(item => (
                    <span key={item} className="inline-flex items-center gap-1 text-xs px-2.5 py-0.5 rounded-full bg-primary/10 text-primary border border-primary/20">
                      {item}
                      <button type="button" aria-label={`Remove ${item}`} onClick={() => toggleAllergen(item)} className="hover:opacity-70">
                        <X className="w-3 h-3" />
                      </button>
                    </span>
                  ))}
                </div>
              )}
              <div className="flex items-center gap-3">
                <Button
                  type="button"
                  size="sm"
                  disabled={accountActionBusy !== null}
                  onClick={handleSaveAllergens}
                  className="rounded-full text-xs"
                >
                  {accountActionBusy === 'allergens' ? 'Saving…' : 'Save Allergen Preferences'}
                </Button>
                {allergenStatus && <span className="text-xs text-muted-foreground" role="status">{allergenStatus}</span>}
              </div>
            </div>
          )}
          <div className="flex flex-wrap gap-3">
            <Button
              type="button"
              variant="outline"
              size="sm"
              disabled={!user || accountActionBusy !== null}
              onClick={handleExportAccountData}
              className="rounded-full text-xs"
            >
              <Download className="w-3.5 h-3.5 mr-1.5" />
              {accountActionBusy === 'export' ? 'Exporting…' : 'Export Server Data'}
            </Button>
            {pendingDeletionReceipt ? (
              <Button
                type="button"
                variant="destructive"
                size="sm"
                disabled={accountActionBusy !== null}
                onClick={handleDeleteAccount}
                className="rounded-full text-xs"
              >
                {accountActionBusy === 'delete' ? 'Resuming Deletion…' : 'Resume Account Deletion'}
              </Button>
            ) : !confirmDelete ? (
              <Button
                type="button"
                variant="outline"
                size="sm"
                disabled={!user || accountActionBusy !== null}
                onClick={() => setConfirmDelete(true)}
                className="rounded-full text-xs text-destructive hover:text-destructive"
              >
                <Trash2 className="w-3.5 h-3.5 mr-1.5" />
                Delete Account
              </Button>
            ) : (
              <div className="flex flex-wrap items-center gap-2">
                <Button
                  type="button"
                  variant="destructive"
                  size="sm"
                  disabled={!user || accountActionBusy !== null}
                  onClick={handleDeleteAccount}
                  className="rounded-full text-xs"
                >
                  {accountActionBusy === 'delete' ? 'Deleting…' : 'Confirm Permanent Deletion'}
                </Button>
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  disabled={accountActionBusy !== null}
                  onClick={() => setConfirmDelete(false)}
                  className="rounded-full text-xs"
                >
                  Cancel
                </Button>
              </div>
            )}
          </div>
          {accountMessage && (
            <p className="text-xs text-muted-foreground mt-3" role="status">
              {accountMessage}
            </p>
          )}
        </div>
      </div>
    </div>
  );
}
