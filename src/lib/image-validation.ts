import sharp from 'sharp';

export type ImagePrevalidationResult =
  | { valid: true; format: 'jpeg' | 'png' | 'webp'; buffer: Buffer; httpStatus: 200; code: ''; error: '' }
  | { valid: false; format?: undefined; buffer?: undefined; httpStatus: number; code: string; error: string };

// Cheap bounded string, data-URI and base64 validation without invoking Sharp CPU decode (RE-010).
export function prevalidateImageUri(dataUri: unknown): ImagePrevalidationResult {
  const fail = (httpStatus: number, code: string, error: string): ImagePrevalidationResult => ({
    valid: false,
    httpStatus,
    code,
    error,
  });
  if (typeof dataUri !== 'string') return fail(400, 'invalid_image', 'An image is required.');
  if (dataUri.length > 4 * 1024 * 1024 - 1024) return fail(413, 'payload_too_large', 'Choose an image smaller than 3 MB.');
  const match = /^data:image\/(jpeg|png|webp);base64,([A-Za-z0-9+/]+={0,2})$/.exec(dataUri);
  if (!match) return fail(415, 'unsupported_format', 'Use a JPEG, PNG or WebP image.');
  const buffer = Buffer.from(match[2], 'base64');
  if (!buffer.length || buffer.toString('base64') !== match[2]) return fail(400, 'corrupted_image', 'Image encoding is invalid.');
  if (buffer.length > 3 * 1024 * 1024) return fail(413, 'payload_too_large', 'Choose an image smaller than 3 MB.');
  return { valid: true, format: match[1] as 'jpeg' | 'png' | 'webp', buffer, httpStatus: 200, code: '', error: '' };
}

export async function validateImagePayload(dataUri: string, cheap = false) {
  const fail = (httpStatus: number, code: string, error: string) => ({ valid: false as const, httpStatus, code, error, normalized: undefined as string | undefined });
  const pre = prevalidateImageUri(dataUri);
  if (!pre.valid) return fail(pre.httpStatus, pre.code, pre.error);
  const { format, buffer } = pre;
  if (cheap) {
    // EI-114: Cheap validation - only header checks, no full decode.
    try {
      const meta = await sharp(buffer).metadata();
      if (meta.format !== format || (meta.pages || 1) !== 1) return fail(415, 'unsupported_format', 'Use a single image with the correct media type.');
      if (!meta.width || !meta.height || meta.width > 6000 || meta.height > 6000) return fail(400, 'dimensions_exceeded', 'Image dimensions exceed the 6000 pixel limit.');
      return { valid: true as const, normalized: undefined, httpStatus: 200, code: '', error: '' };
    } catch { return fail(400, 'corrupted_image', 'The image header is invalid.'); }
  }
  try {
    const decoder = sharp(buffer, { limitInputPixels: 25_000_000, failOn: 'warning' }).timeout({ seconds: 5 });
    const meta = await decoder.metadata();
    if (meta.format !== format || (meta.pages || 1) !== 1) return fail(415, 'unsupported_format', 'Use a single image with the correct media type.');
    if (!meta.width || !meta.height || meta.width > 6000 || meta.height > 6000) return fail(400, 'dimensions_exceeded', 'Image dimensions exceed the 6000 pixel limit.');
    // Full decode rejects corrupt pixel streams; rotate before stripping metadata.
    const normalized = await decoder.rotate().resize(1800, 1800, { fit: 'inside', withoutEnlargement: true }).jpeg({ quality: 90 }).toBuffer();
    return { valid: true as const, normalized: `data:image/jpeg;base64,${normalized.toString('base64')}`, httpStatus: 200, code: '', error: '' };
  } catch { return fail(400, 'corrupted_image', 'The image is damaged or exceeds decoder limits.'); }
}
