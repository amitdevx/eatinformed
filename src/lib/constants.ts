/**
 * Application-wide constants
 */

// Base URL for the application - use environment variable or fallback to default
export const PRODUCTION_SITE_URL = 'https://eatinformed.amitdevx.me';
export const SITE_URL = process.env.NEXT_PUBLIC_SITE_URL || PRODUCTION_SITE_URL;

// Site metadata
export const SITE_NAME = 'EatInformed';
export const SITE_DESCRIPTION = 'Instant food product analysis. Snap or upload any food label to decode ingredients, nutrition facts, and NOVA processing levels.';
