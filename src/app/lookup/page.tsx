'use client';

import { FormEvent, useState } from 'react';
import Link from 'next/link';
import Image from 'next/image';
import { ArrowLeft, ExternalLink, Loader2, Search } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import type { PublicProduct } from '@/lib/public-product';

export default function ProductLookupPage() {
  const [barcode, setBarcode] = useState('');
  const [product, setProduct] = useState<PublicProduct | null>(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setLoading(true);
    setError('');
    setProduct(null);
    try {
      const response = await fetch(`/api/products?barcode=${encodeURIComponent(barcode)}`);
      const body = await response.json();
      if (!response.ok) throw new Error(body.error || 'Product lookup failed.');
      setProduct(body.product as PublicProduct);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Product lookup failed. Try again.');
    } finally {
      setLoading(false);
    }
  }

  return (
    <main className="mx-auto w-full max-w-2xl px-4 py-8 sm:py-12">
      <Link href="/" className="mb-7 inline-flex min-h-11 items-center gap-2 text-sm text-muted-foreground hover:text-foreground">
        <ArrowLeft className="h-4 w-4" /> Home
      </Link>
      <section className="rounded-3xl border border-border bg-card p-5 shadow-sm sm:p-8">
        <p className="text-xs font-semibold uppercase tracking-[0.16em] text-primary">Public product reference</p>
        <h1 className="mt-2 text-3xl font-semibold tracking-tight">Look up a barcode</h1>
        <p className="mt-2 max-w-xl text-sm leading-6 text-muted-foreground">
          Search the public Open Food Facts database without signing in. Reference entries can be incomplete or out of date; check the package for current label details.
        </p>
        <form onSubmit={submit} className="mt-6 flex flex-col gap-3 sm:flex-row">
          <label className="sr-only" htmlFor="barcode">Product barcode</label>
          <Input
            id="barcode"
            inputMode="numeric"
            autoComplete="off"
            pattern="[0-9]{8}|[0-9]{12}|[0-9]{13}|[0-9]{14}"
            maxLength={14}
            value={barcode}
            onChange={event => setBarcode(event.target.value.replace(/\D/g, ''))}
            placeholder="8, 12, 13, or 14 digits"
            aria-describedby="barcode-help"
            className="h-12 rounded-2xl font-mono"
            required
          />
          <Button type="submit" disabled={loading || barcode.length < 8} className="h-12 rounded-2xl px-6">
            {loading ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <Search className="mr-2 h-4 w-4" />}
            Look up
          </Button>
        </form>
        <p id="barcode-help" className="mt-2 text-xs text-muted-foreground">No account, photo, or allergy profile is sent for this lookup.</p>
        {error && <p role="alert" className="mt-5 rounded-2xl border border-destructive/30 bg-destructive/5 p-4 text-sm text-destructive">{error}</p>}
        {product && (
          <article className="mt-6 rounded-2xl border border-border bg-background p-4 sm:p-5" aria-live="polite">
            <div className="flex items-start gap-4">
              {product.imageUrl && <Image src={product.imageUrl} alt="" width={80} height={80} unoptimized className="h-20 w-20 rounded-xl bg-muted object-contain" />}
              <div className="min-w-0 flex-1">
                <h2 className="text-lg font-semibold">{product.name || 'Name not listed'}</h2>
                <p className="mt-1 text-sm text-muted-foreground">{[product.brand, product.quantity].filter(Boolean).join(' · ') || 'Brand and package size not listed'}</p>
                <p className="mt-2 font-mono text-xs text-muted-foreground">{product.barcode}</p>
              </div>
              {product.nutritionGrade && <span className="rounded-lg border border-border px-2.5 py-1 text-xs font-bold">Nutri-Score {product.nutritionGrade.toUpperCase()}</span>}
            </div>
            {product.ingredients && <section className="mt-5"><h3 className="text-sm font-semibold">Listed ingredients</h3><p className="mt-1 whitespace-pre-wrap text-sm leading-6 text-muted-foreground">{product.ingredients}</p></section>}
            {(product.allergens.length > 0 || product.additives.length > 0) && (
              <section className="mt-5 grid gap-4 sm:grid-cols-2">
                {product.allergens.length > 0 && <div><h3 className="text-sm font-semibold">Database allergen tags</h3><p className="mt-1 text-sm text-muted-foreground">{product.allergens.join(', ')}</p></div>}
                {product.additives.length > 0 && <div><h3 className="text-sm font-semibold">Database additive tags</h3><p className="mt-1 text-sm text-muted-foreground">{product.additives.join(', ')}</p></div>}
              </section>
            )}
            <a href={product.sourceUrl} target="_blank" rel="noreferrer" className="mt-5 inline-flex min-h-11 items-center gap-2 text-sm text-primary underline underline-offset-4">
              View source record <ExternalLink className="h-3.5 w-3.5" />
            </a>
            <p className="mt-3 text-xs text-muted-foreground">Source: Open Food Facts, licensed under ODbL. This reference does not verify the package in your hand.</p>
          </article>
        )}
      </section>
      <div className="mt-5 text-center text-sm text-muted-foreground">
        Need current package details? <Link href="/check" className="text-primary underline underline-offset-4">Scan the label</Link>
      </div>
    </main>
  );
}
