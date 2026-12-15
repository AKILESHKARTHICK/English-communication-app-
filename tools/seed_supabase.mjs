#!/usr/bin/env node
/**
 * One-time admin seed script for importing real SpeakUp content from JSON or CSV
 * files into Supabase tables using SUPABASE_URL and SUPABASE_SECRET_KEY from .env.
 *
 * Usage:
 *   node tools/seed_supabase.mjs --table lessons --file path/to/lessons.json
 *   node tools/seed_supabase.mjs --table questions --file path/to/questions.csv
 *   node tools/seed_supabase.mjs --table speaking_topics --file path/to/topics.json
 *   node tools/seed_supabase.mjs --table daily_challenges --file path/to/challenges.json
 *   node tools/seed_supabase.mjs --table pronounce_words --file path/to/words.json
 *   node tools/seed_supabase.mjs --table premium_plans --file path/to/plans.json
 */

import fs from "node:fs";
import path from "node:path";

const ALLOWED_TABLES = new Set([
  "lessons",
  "questions",
  "speaking_topics",
  "daily_challenges",
  "pronounce_words",
  "premium_plans",
]);

function loadDotEnv(envPath) {
  const result = {};
  if (!fs.existsSync(envPath)) return result;
  const lines = fs.readFileSync(envPath, "utf8").split(/\r?\n/);
  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const eq = trimmed.indexOf("=");
    if (eq === -1) continue;
    const key = trimmed.slice(0, eq).trim();
    const val = trimmed.slice(eq + 1).trim();
    result[key] = val;
  }
  return result;
}

function parseCsvLine(line) {
  const out = [];
  let cur = "";
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === '"') {
      if (inQuotes && line[i + 1] === '"') {
        cur += '"';
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch === "," && !inQuotes) {
      out.push(cur);
      cur = "";
    } else {
      cur += ch;
    }
  }
  out.push(cur);
  return out.map((s) => s.trim());
}

function parseCsv(text) {
  const lines = text
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean);
  if (lines.length < 2) return [];
  const headers = parseCsvLine(lines[0]);
  return lines.slice(1).map((line) => {
    const values = parseCsvLine(line);
    const row = {};
    headers.forEach((h, idx) => {
      row[h] = values[idx] ?? "";
    });
    return row;
  });
}

function normalizeRow(table, row, index = 0, meta = {}) {
  switch (table) {
    case "lessons":
      return {
        id: String(row.id),
        title: String(row.title),
        section: String(row.section),
        level: String(row.level ?? "All"),
        order_index: Number(row.order_index ?? row.orderIndex ?? 0),
        unlock_threshold: Number(row.unlock_threshold ?? row.unlockThreshold ?? 50),
      };
    case "questions": {
      let options = row.options;
      if (typeof options === "string") {
        options = options.startsWith("[")
          ? JSON.parse(options)
          : options.split("|").map((s) => s.trim());
      }
      const audioText =
        row.audio_text ?? row.audioText ?? null;
      const isPlacementRaw = row.is_placement ?? row.isPlacement;
      const isPlacement =
        isPlacementRaw === undefined
          ? meta.test === "placement"
          : isPlacementRaw === true ||
            String(isPlacementRaw).toLowerCase() === "true";
      return {
        id: String(row.id),
        section: String(row.section),
        question: String(row.question),
        options,
        correct_index: Number(row.correct_index ?? row.correctIndex),
        explanation: String(row.explanation ?? ""),
        marks: Number(row.marks ?? 1),
        audio_text: audioText ? String(audioText) : null,
        is_placement: isPlacement,
        order_index: Number(row.order_index ?? row.orderIndex ?? index),
      };
    }
    case "speaking_topics":
      return {
        id: String(row.id),
        title: String(row.title),
        level: String(row.level),
        estimated_minutes: Number(row.estimated_minutes ?? row.estimatedMinutes ?? 2),
        target_seconds: Number(row.target_seconds ?? row.targetSeconds ?? 90),
        order_index: Number(row.order_index ?? row.orderIndex ?? 0),
      };
    case "daily_challenges":
      return {
        id: String(row.id),
        prompt: String(row.prompt),
        instruction: String(row.instruction ?? ""),
      };
    case "pronounce_words":
      return {
        id: String(row.id),
        word: String(row.word),
        phonetic: String(row.phonetic ?? ""),
        tip: String(row.tip ?? ""),
        example: String(row.example ?? ""),
        order_index: Number(row.order_index ?? row.orderIndex ?? 0),
      };
    case "premium_plans":
      return {
        id: String(row.id),
        product_id: String(row.product_id ?? row.productId),
        duration_label: String(row.duration_label ?? row.durationLabel),
        price_label: String(row.price_label ?? row.priceLabel),
        price_inr: Number(row.price_inr ?? row.priceInr),
        badge_label: row.badge_label ?? row.badgeLabel ?? null,
        order_index: Number(row.order_index ?? row.orderIndex ?? 0),
        is_active:
          row.is_active === undefined && row.isActive === undefined
            ? true
            : Boolean(row.is_active ?? row.isActive),
      };
    default:
      return row;
  }
}

function parseArgs(argv) {
  const args = {};
  for (let i = 2; i < argv.length; i++) {
    if (argv[i] === "--table" && argv[i + 1]) args.table = argv[++i];
    if (argv[i] === "--file" && argv[i + 1]) args.file = argv[++i];
  }
  return args;
}

async function main() {
  const { table, file } = parseArgs(process.argv);
  if (!table || !file || !ALLOWED_TABLES.has(table)) {
    console.error(
      "Usage: node tools/seed_supabase.mjs --table <lessons|questions|speaking_topics|daily_challenges|pronounce_words|premium_plans> --file <path.json|path.csv>",
    );
    process.exit(1);
  }

  const env = {
    ...loadDotEnv(path.resolve(".env")),
    ...process.env,
  };
  const baseUrl = (env.SUPABASE_URL || "")
    .replace(/\/+$/, "")
    .replace(/\/rest\/v1$/, "");
  const secretKey = env.SUPABASE_SECRET_KEY || "";

  if (!baseUrl || !secretKey) {
    console.error("Missing SUPABASE_URL or SUPABASE_SECRET_KEY in .env");
    process.exit(1);
  }

  const fullPath = path.resolve(file);
  if (!fs.existsSync(fullPath)) {
    console.error(`File not found: ${fullPath}`);
    process.exit(1);
  }

  const raw = fs.readFileSync(fullPath, "utf8");
  const parsed = fullPath.toLowerCase().endsWith(".csv")
    ? parseCsv(raw)
    : JSON.parse(raw);
  const records = Array.isArray(parsed)
    ? parsed
    : Array.isArray(parsed?.questions)
      ? parsed.questions
      : null;

  if (!Array.isArray(records) || records.length === 0) {
    console.error("Input file must contain a non-empty array or CSV rows.");
    process.exit(1);
  }

  const meta =
    parsed && !Array.isArray(parsed) && typeof parsed === "object" ? parsed : {};
  const rows = records.map((r, idx) => normalizeRow(table, r, idx, meta));
  const res = await fetch(`${baseUrl}/rest/v1/${table}`, {
    method: "POST",
    headers: {
      apikey: secretKey,
      "Content-Type": "application/json",
      Prefer: "resolution=merge-duplicates,return=representation",
    },
    body: JSON.stringify(rows),
  });

  if (!res.ok) {
    const errText = await res.text();
    console.error(`Import failed (${res.status}): ${errText}`);
    process.exit(1);
  }

  const inserted = await res.json();
  console.log(`Imported ${inserted.length} row(s) into "${table}".`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
