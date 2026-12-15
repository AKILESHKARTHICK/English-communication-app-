#!/usr/bin/env node
/**
 * Generates and upserts today's IST daily lessons, speaking topics, daily challenge,
 * and premium plans into Supabase using SUPABASE_URL + SUPABASE_SECRET_KEY in .env.
 *
 * Usage:
 *   node tools/generate_daily_content.mjs
 *   node tools/generate_daily_content.mjs --date 2026-12-11
 */

import fs from "node:fs";
import path from "node:path";

function loadDotEnv(envPath) {
  const result = {};
  if (!fs.existsSync(envPath)) return result;
  for (const line of fs.readFileSync(envPath, "utf8").split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const eq = trimmed.indexOf("=");
    if (eq === -1) continue;
    result[trimmed.slice(0, eq).trim()] = trimmed.slice(eq + 1).trim();
  }
  return result;
}

function getArgDate() {
  const idx = process.argv.indexOf("--date");
  if (idx !== -1 && process.argv[idx + 1]) {
    return process.argv[idx + 1].trim();
  }
  const nowIst = new Date(Date.now() + 5.5 * 60 * 60 * 1000);
  return nowIst.toISOString().slice(0, 10);
}

async function main() {
  const env = { ...loadDotEnv(path.resolve(".env")), ...process.env };
  const baseUrl = (env.SUPABASE_URL || "").replace(/\/+$/, "").replace(/\/rest\/v1$/, "");
  const secretKey = env.SUPABASE_SECRET_KEY || "";
  if (!baseUrl || !secretKey) {
    console.error("Missing SUPABASE_URL or SUPABASE_SECRET_KEY in .env");
    process.exit(1);
  }

  const dateKey = getArgDate();
  const res = await fetch(`${baseUrl}/rest/v1/rpc/generate_daily_speakup_content`, {
    method: "POST",
    headers: {
      apikey: secretKey,
      Authorization: `Bearer ${secretKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ target_date: dateKey }),
  });

  if (!res.ok) {
    const errText = await res.text();
    console.error(
      `Failed (${res.status}): ${errText}\nRun supabase/daily_content_and_plans.sql in Supabase Dashboard -> SQL Editor first.`,
    );
    process.exit(1);
  }

  const output = await res.json();
  console.log("Daily SpeakUp content + premium plans synced:", JSON.stringify(output));
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
