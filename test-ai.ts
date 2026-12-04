import { config } from 'dotenv';
import { readFile } from 'node:fs/promises';
config({ path: '.env.local' });

function detectMime(bytes: Buffer): 'image/jpeg' | 'image/png' | 'image/webp' {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'image/jpeg';
  if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) return 'image/png';
  if (bytes.length >= 12 && bytes.subarray(0, 4).toString('ascii') === 'RIFF' && bytes.subarray(8, 12).toString('ascii') === 'WEBP') return 'image/webp';
  throw new Error('Unsupported image format: provide a valid JPEG, PNG, or WebP file.');
}

async function main() {
  if (!process.argv[2]) throw new Error('Usage: npx tsx test-ai.ts <path/to/label.(jpg|png|webp)>');
  const { validateImagePayload } = await import('./src/lib/image-validation');
  const { analyzeProduct } = await import('./src/ai/flows/product-analysis');
  const bytes = await readFile(process.argv[2]);
  const mime = detectMime(bytes);
  const image = await validateImagePayload(`data:${mime};base64,${bytes.toString('base64')}`);
  if (!image.valid) throw new Error(image.error);
  const started = Date.now();
  const result = await analyzeProduct(image.normalized!);
  console.log(JSON.stringify({ status: result.status, durationMs: Date.now() - started, result }, null, 2));
}
main().catch(error => { console.error(error instanceof Error ? error.message : 'Live test failed'); process.exitCode = 1; });
