/**
 * Application-wide constants
 */

// Base URL for the application - use environment variable or fallback to default
export const PRODUCTION_SITE_URL = 'https://eatinformed.amitdevx.me';
// Browser guests can link their saved Firebase session only on its original origin.
export const LEGACY_GUEST_RECOVERY_URL = 'https://eatinformed.amitdevx.tech/legacy-guest';
export const SITE_URL = process.env.NEXT_PUBLIC_SITE_URL || PRODUCTION_SITE_URL;

// Site metadata
export const SITE_NAME = 'EatInformed';
export const SITE_DESCRIPTION = 'Instant food product analysis. Snap or upload any food label to decode ingredients, nutrition facts, and NOVA processing levels.';
