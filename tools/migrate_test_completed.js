#!/usr/bin/env node
/**
 * One-time migration script for existing SpeakUp users in Cloud Firestore.
 *
 * Scans the "tests" collection and ensures every user `uid` who already has
 * a completed test document has `users/{uid}.testCompleted = true` (plus their
 * placed `level` and `lastPlacementAt` if missing or still 'Unplaced').
 *
 * Usage:
 *   node tools/migrate_test_completed.js --dry-run
 *   node tools/migrate_test_completed.js
 */

const fs = require("fs");

function parseArgs(argv) {
  return {
    dryRun: argv.includes("--dry-run"),
  };
}

function toTimestampMillis(value) {
  if (!value) return 0;
  if (typeof value.toMillis === "function") return value.toMillis();
  if (typeof value === "string") {
    const ms = Date.parse(value);
    return Number.isFinite(ms) ? ms : 0;
  }
  return 0;
}

/**
 * Pure planner computing which `users/{uid}` documents need `testCompleted: true`.
 */
function findUsersNeedingMigration(testDocs, userDocsById) {
  const latestTestByUid = new Map();

  for (const doc of testDocs) {
    const data = doc.data || {};
    const uid = typeof data.uid === "string" ? data.uid.trim() : "";
    if (!uid) continue;

    const testType =
      typeof data.testType === "string" ? data.testType.trim() : "placement";
    if (testType === "placement_draft") continue;

    const createdMs = toTimestampMillis(data.createdAt);
    const existing = latestTestByUid.get(uid);
    const isPlacement = testType === "placement";
    const existingIsPlacement = existing?.isPlacement === true;

    if (
      !existing ||
      (isPlacement && !existingIsPlacement) ||
      (isPlacement === existingIsPlacement && createdMs >= existing.createdMs)
    ) {
      latestTestByUid.set(uid, {
        uid,
        isPlacement,
        level: typeof data.level === "string" ? data.level.trim() : "",
        createdAt: data.createdAt || null,
        createdMs,
      });
    }
  }

  const updates = [];
  let alreadyCompletedCount = 0;

  for (const [uid, testInfo] of latestTestByUid.entries()) {
    const userData = userDocsById.get(uid) || null;
    if (userData && userData.testCompleted === true) {
      alreadyCompletedCount += 1;
      continue;
    }

    const patch = { testCompleted: true };
    const currentLevel =
      userData && typeof userData.level === "string" ? userData.level.trim() : "";
    if (
      testInfo.level &&
      testInfo.level !== "Unplaced" &&
      (!currentLevel || currentLevel === "Unplaced")
    ) {
      patch.level = testInfo.level;
    }
    if ((!userData || !userData.lastPlacementAt) && testInfo.createdAt) {
      patch.lastPlacementAt = testInfo.createdAt;
    }

    updates.push({ uid, patch });
  }

  return {
    totalTestDocs: testDocs.length,
    usersWithCompletedTests: latestTestByUid.size,
    alreadyCompletedCount,
    updates,
  };
}

async function runCli() {
  const args = parseArgs(process.argv);
  const credsPath = (process.env.GOOGLE_APPLICATION_CREDENTIALS || "").trim();
  if (!credsPath) {
    console.error(
      "ERROR: GOOGLE_APPLICATION_CREDENTIALS environment variable is not set.",
    );
    process.exit(1);
  }
  if (!fs.existsSync(credsPath)) {
    console.error(
      `ERROR: Service account key file not found at GOOGLE_APPLICATION_CREDENTIALS=${credsPath}`,
    );
    process.exit(1);
  }

  let admin;
  try {
    admin = require("firebase-admin");
  } catch (_) {
    console.error(
      'ERROR: "firebase-admin" is not installed in tools/. Run: cd tools && npm install',
    );
    process.exit(1);
  }

  if (admin.apps.length === 0) {
    admin.initializeApp({
      credential: admin.credential.applicationDefault(),
    });
  }

  const db = admin.firestore();
  const [testsSnap, usersSnap] = await Promise.all([
    db.collection("tests").get(),
    db.collection("users").get(),
  ]);

  const testDocs = testsSnap.docs.map((d) => ({ id: d.id, data: d.data() }));
  const userDocsById = new Map();
  usersSnap.docs.forEach((d) => userDocsById.set(d.id, d.data()));

  const plan = findUsersNeedingMigration(testDocs, userDocsById);
  console.log("=== Placement Migration Summary ===");
  console.log(`Total docs in "tests"             : ${plan.totalTestDocs}`);
  console.log(`Distinct users with tests         : ${plan.usersWithCompletedTests}`);
  console.log(`Already testCompleted == true     : ${plan.alreadyCompletedCount}`);
  console.log(`Users needing testCompleted=true  : ${plan.updates.length}`);

  if (args.dryRun || plan.updates.length === 0) {
    if (args.dryRun) {
      console.log("\nDRY RUN: No changes written to Firestore.");
      for (const item of plan.updates) {
        console.log(`  Would update users/${item.uid}:`, JSON.stringify(item.patch));
      }
    } else {
      console.log("\nNothing to migrate.");
    }
    return;
  }

  const BATCH_SIZE = 400;
  const usersCollection = db.collection("users");
  for (let start = 0; start < plan.updates.length; start += BATCH_SIZE) {
    const batch = db.batch();
    const slice = plan.updates.slice(start, start + BATCH_SIZE);
    for (const item of slice) {
      batch.set(usersCollection.doc(item.uid), item.patch, { merge: true });
    }
    await batch.commit();
  }

  console.log(`\nMigration complete. Updated ${plan.updates.length} user(s).`);
}

if (require.main === module) {
  runCli().catch((err) => {
    console.error(`Migration failed: ${err.message || err}`);
    process.exit(1);
  });
}

module.exports = { findUsersNeedingMigration };
