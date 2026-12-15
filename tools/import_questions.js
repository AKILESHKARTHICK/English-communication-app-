#!/usr/bin/env node
/**
 * Imports SpeakUp placement test questions from tools/data/placement_questions.json
 * into the Cloud Firestore "questions" collection using question "id" as the
 * Firestore document ID (idempotent upsert).
 *
 * Usage:
 *   node tools/import_questions.js --dry-run
 *   node tools/import_questions.js
 *   node tools/import_questions.js --file path/to/questions.json
 */

const fs = require("fs");
const path = require("path");

const DEFAULT_INPUT_PATH = path.resolve(
  __dirname,
  "data",
  "placement_questions.json",
);

const EXPECTED_SECTION_COUNTS = Object.freeze({
  pronunciation: 15,
  speaking: 10,
  grammar: 10,
  vocabulary: 5,
  listening: 10,
});

const SECTION_ORDER = Object.freeze([
  "pronunciation",
  "speaking",
  "grammar",
  "vocabulary",
  "listening",
]);

function parseArgs(argv) {
  const args = {
    dryRun: false,
    file: DEFAULT_INPUT_PATH,
  };
  for (let i = 2; i < argv.length; i++) {
    const token = argv[i];
    if (token === "--dry-run") {
      args.dryRun = true;
    } else if (token === "--file" && argv[i + 1]) {
      args.file = path.resolve(argv[++i]);
    }
  }
  return args;
}

function loadRawQuestions(filePath) {
  if (!fs.existsSync(filePath)) {
    throw new Error(
      `Question bank file not found at: ${filePath}\nPlace your JSON file at tools/data/placement_questions.json and try again.`,
    );
  }
  let parsed;
  try {
    parsed = JSON.parse(fs.readFileSync(filePath, "utf8"));
  } catch (err) {
    throw new Error(`Invalid JSON in ${filePath}: ${err.message}`);
  }
  const questions = Array.isArray(parsed)
    ? parsed
    : Array.isArray(parsed?.questions)
      ? parsed.questions
      : null;
  if (!questions) {
    throw new Error(
      'Expected JSON root to be an array of questions or { "questions": [...] }.',
    );
  }
  return questions;
}

function validateQuestions(questions) {
  const errors = [];
  if (!Array.isArray(questions)) {
    return {
      valid: false,
      errors: ["Questions payload must be a JSON array."],
      summary: null,
    };
  }

  if (questions.length !== 50) {
    errors.push(`Expected exactly 50 questions, found ${questions.length}.`);
  }

  const seenIds = new Set();
  const duplicateIds = new Set();
  const sectionCounts = {
    pronunciation: 0,
    speaking: 0,
    grammar: 0,
    vocabulary: 0,
    listening: 0,
  };
  let totalMarks = 0;
  let listeningWithAudioCount = 0;

  questions.forEach((raw, idx) => {
    const label = `Question #${idx + 1}`;
    if (!raw || typeof raw !== "object") {
      errors.push(`${label}: must be an object.`);
      return;
    }

    const id = typeof raw.id === "string" ? raw.id.trim() : "";
    if (!id) {
      errors.push(`${label}: missing non-empty string "id".`);
    } else {
      if (seenIds.has(id)) {
        duplicateIds.add(id);
      }
      seenIds.add(id);
    }

    const section =
      typeof raw.section === "string" ? raw.section.trim().toLowerCase() : "";
    if (!SECTION_ORDER.includes(section)) {
      errors.push(
        `${label} (${id || "no-id"}): invalid section "${raw.section}". Allowed: ${SECTION_ORDER.join(", ")}.`,
      );
    } else {
      sectionCounts[section] += 1;
    }

    const prompt = typeof raw.question === "string" ? raw.question.trim() : "";
    if (!prompt) {
      errors.push(`${label} (${id || "no-id"}): missing "question" text.`);
    }

    if (!Array.isArray(raw.options) || raw.options.length !== 4) {
      errors.push(
        `${label} (${id || "no-id"}): "options" must be an array of exactly 4 strings.`,
      );
    } else {
      const cleaned = raw.options.map((o) =>
        typeof o === "string" ? o.trim() : "",
      );
      if (cleaned.some((o) => o.length === 0)) {
        errors.push(
          `${label} (${id || "no-id"}): all 4 options must be non-empty strings.`,
        );
      } else if (new Set(cleaned).size !== 4) {
        errors.push(
          `${label} (${id || "no-id"}): all 4 options must be distinct.`,
        );
      }
    }

    if (
      !Number.isInteger(raw.correctIndex) ||
      raw.correctIndex < 0 ||
      raw.correctIndex > 3
    ) {
      errors.push(
        `${label} (${id || "no-id"}): "correctIndex" must be an integer between 0 and 3 (found ${JSON.stringify(raw.correctIndex)}).`,
      );
    }

    const marks = raw.marks === undefined ? 1 : Number(raw.marks);
    if (!Number.isFinite(marks) || marks <= 0) {
      errors.push(
        `${label} (${id || "no-id"}): "marks" must be a positive number (found ${JSON.stringify(raw.marks)}).`,
      );
    } else {
      totalMarks += marks;
    }

    if (section === "listening") {
      const audioText =
        typeof raw.audioText === "string" ? raw.audioText.trim() : "";
      if (!audioText) {
        errors.push(
          `${label} (${id || "no-id"}): listening question must include non-empty "audioText".`,
        );
      } else {
        listeningWithAudioCount += 1;
      }
    }
  });

  if (duplicateIds.size > 0) {
    errors.push(
      `Duplicate question ids found: ${Array.from(duplicateIds).join(", ")}.`,
    );
  }

  if (totalMarks !== 50) {
    errors.push(`Total marks must equal 50, found ${totalMarks}.`);
  }

  for (const section of SECTION_ORDER) {
    const actual = sectionCounts[section];
    const expected = EXPECTED_SECTION_COUNTS[section];
    if (actual !== expected) {
      errors.push(
        `Section "${section}" must have ${expected} questions, found ${actual}.`,
      );
    }
  }

  return {
    valid: errors.length === 0,
    errors,
    summary: {
      totalQuestions: questions.length,
      totalMarks,
      sectionCounts,
      listeningWithAudioCount,
    },
  };
}

function buildFirestoreDoc(raw, index, serverTimestamp) {
  const section = raw.section.trim().toLowerCase();
  const doc = {
    id: raw.id.trim(),
    section,
    question: raw.question.trim(),
    options: raw.options.map((o) => String(o).trim()),
    correctIndex: raw.correctIndex,
    explanation: typeof raw.explanation === "string" ? raw.explanation.trim() : "",
    marks: raw.marks === undefined ? 1 : Number(raw.marks),
    isPlacement: raw.isPlacement === undefined ? true : Boolean(raw.isPlacement),
    orderIndex:
      Number.isInteger(raw.orderIndex) && raw.orderIndex >= 0
        ? raw.orderIndex
        : index,
    updatedAt: serverTimestamp,
  };
  if (typeof raw.audioText === "string" && raw.audioText.trim().length > 0) {
    doc.audioText = raw.audioText.trim();
  }
  if (typeof raw.difficulty === "string" && raw.difficulty.trim().length > 0) {
    doc.difficulty = raw.difficulty.trim();
  }
  return doc;
}

function printSummary(title, summary) {
  console.log(`\n=== ${title} ===`);
  console.log(`Total questions : ${summary.totalQuestions}`);
  console.log(`Total marks     : ${summary.totalMarks}`);
  console.log("Count per section:");
  for (const section of SECTION_ORDER) {
    console.log(`  - ${section.padEnd(14)}: ${summary.sectionCounts[section]}`);
  }
  console.log(`Listening audio : ${summary.listeningWithAudioCount} with audioText`);
}

async function runCli() {
  const args = parseArgs(process.argv);
  console.log(`Reading placement questions from: ${args.file}`);

  const questions = loadRawQuestions(args.file);
  const validation = validateQuestions(questions);
  if (!validation.valid) {
    console.error("\nValidation failed. No questions were written to Firestore:");
    for (const err of validation.errors) {
      console.error(`  x ${err}`);
    }
    process.exit(1);
  }

  printSummary("Validation Summary", validation.summary);

  if (args.dryRun) {
    console.log("\nDRY RUN: Validation passed. No changes written to Firestore.");
    return;
  }

  const credsPath = (process.env.GOOGLE_APPLICATION_CREDENTIALS || "").trim();
  if (!credsPath) {
    console.error(
      "\nERROR: GOOGLE_APPLICATION_CREDENTIALS environment variable is not set.",
    );
    console.error(
      "Set it to your Firebase service account JSON key path and re-run.",
    );
    process.exit(1);
  }
  if (!fs.existsSync(credsPath)) {
    console.error(
      `\nERROR: Service account key file not found at GOOGLE_APPLICATION_CREDENTIALS=${credsPath}`,
    );
    process.exit(1);
  }

  let admin;
  try {
    admin = require("firebase-admin");
  } catch (err) {
    console.error(
      '\nERROR: "firebase-admin" is not installed in tools/. Run: cd tools && npm install',
    );
    process.exit(1);
  }

  if (admin.apps.length === 0) {
    admin.initializeApp({
      credential: admin.credential.applicationDefault(),
    });
  }

  const db = admin.firestore();
  const collectionRef = db.collection("questions");
  const serverTs = admin.firestore.FieldValue.serverTimestamp();

  // Firestore batch limit is 500 writes; 50 questions fit cleanly in a single batch,
  // with chunking retained in case larger sets are ever checked after validation.
  const BATCH_SIZE = 400;
  for (let start = 0; start < questions.length; start += BATCH_SIZE) {
    const batch = db.batch();
    const slice = questions.slice(start, start + BATCH_SIZE);
    slice.forEach((raw, offset) => {
      const id = raw.id.trim();
      const docRef = collectionRef.doc(id);
      batch.set(docRef, buildFirestoreDoc(raw, start + offset, serverTs));
    });
    await batch.commit();
  }

  console.log("\nImport complete. Verifying counts from Firestore...");
  const snap = await collectionRef.where("isPlacement", "==", true).get();
  const verifiedCounts = {
    pronunciation: 0,
    speaking: 0,
    grammar: 0,
    vocabulary: 0,
    listening: 0,
  };
  let verifiedTotalMarks = 0;
  let verifiedListeningAudio = 0;

  snap.forEach((doc) => {
    const data = doc.data();
    const section = String(data.section || "").trim().toLowerCase();
    if (section in verifiedCounts) {
      verifiedCounts[section] += 1;
    }
    verifiedTotalMarks += Number(data.marks || 0);
    if (
      section === "listening" &&
      typeof data.audioText === "string" &&
      data.audioText.trim().length > 0
    ) {
      verifiedListeningAudio += 1;
    }
  });

  printSummary("Firestore Verified Counts", {
    totalQuestions: snap.size,
    totalMarks: verifiedTotalMarks,
    sectionCounts: verifiedCounts,
    listeningWithAudioCount: verifiedListeningAudio,
  });
}

if (require.main === module) {
  runCli().catch((err) => {
    console.error(`\nImport failed: ${err.message || err}`);
    process.exit(1);
  });
}

module.exports = {
  EXPECTED_SECTION_COUNTS,
  SECTION_ORDER,
  loadRawQuestions,
  validateQuestions,
  buildFirestoreDoc,
};
