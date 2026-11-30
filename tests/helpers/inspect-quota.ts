import { adminDb } from '../../src/lib/firebase-admin';
import { ScanStore } from '../../src/lib/quota';

async function main() {
  if (!adminDb || !process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('This test helper requires the Firestore emulator.');
  }
  const quota = await new ScanStore(adminDb).inspect({ uid: process.argv[2], isGuest: true });
  console.log(quota.remaining);
  await adminDb.terminate();
}

main().catch(error => { console.error(error); process.exitCode = 1; });
