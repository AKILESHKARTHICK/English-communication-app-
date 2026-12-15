# SpeakUp Admin Data Tools

## 1. Import Placement Questions to Cloud Firestore (`tools/import_questions.js`)

Imports your 50 real placement questions from `tools/data/placement_questions.json` into Firestore collection `"questions"` using each question's `"id"` as the document ID (safe to re-run to update without creating duplicates).

### Validation Rules Checked Before Writing
- Exactly **50** questions
- Unique non-empty `"id"` per question
- **4** distinct non-empty `"options"` per question
- `"correctIndex"` integer `0..3`
- Total `"marks"` equals **50**
- Section counts:
  - `pronunciation`: **15**
  - `speaking`: **10**
  - `grammar`: **10**
  - `vocabulary`: **5**
  - `listening`: **10**
- Non-empty `"audioText"` required on every `listening` question

### Exact Run Steps

1. Install dependencies:
   ```bash
   cd tools
   npm install
   cd ..
   ```

2. Download a Firebase Admin service-account JSON key from **Firebase Console -> Project Settings -> Service accounts -> Generate new private key**, save it outside git (for example `tools/serviceAccountKey.json`, which is ignored by `.gitignore`), and set `GOOGLE_APPLICATION_CREDENTIALS`:

   - **PowerShell (Windows):**
     ```powershell
     $env:GOOGLE_APPLICATION_CREDENTIALS="C:\path\to\tools\serviceAccountKey.json"
     ```
   - **macOS / Linux (bash/zsh):**
     ```bash
     export GOOGLE_APPLICATION_CREDENTIALS="/path/to/tools/serviceAccountKey.json"
     ```

3. Run the validation dry run first (does not write to Firestore):
   ```bash
   node tools/import_questions.js --dry-run
   ```

4. Run the real import (writes to Firestore and prints verified section counts from Firestore):
   ```bash
   node tools/import_questions.js
   ```

5. Deploy Firestore security rules:
   ```bash
   firebase deploy --only firestore:rules
   ```

## 1b. Backfill `testCompleted` for Existing Users (`tools/migrate_test_completed.js`)

Sets `users/{uid}.testCompleted = true` for any existing user who already has a completed test document in `"tests"`:

```powershell
$env:GOOGLE_APPLICATION_CREDENTIALS="C:\path\to\tools\serviceAccountKey.json"
node tools/migrate_test_completed.js --dry-run
node tools/migrate_test_completed.js
```

---

## 2. Supabase Curriculum Seeder (`tools/seed_supabase.mjs`)

Imports your real curriculum, questions, challenges, pronunciation words, and subscription plans into Supabase from JSON or CSV files using `SUPABASE_URL` and `SUPABASE_SECRET_KEY` from `.env`.

1. Run `supabase/schema.sql` in your Supabase Dashboard **SQL Editor**.
2. Ensure `.env` has `SUPABASE_URL` and `SUPABASE_SECRET_KEY`.
3. Run:
   ```bash
   node tools/seed_supabase.mjs --table <table_name> --file <path/to/data.json|csv>
   ```

Supported `--table` values and expected fields:
- **`lessons`**: `id`, `title`, `section` (`pronunciation|grammar|vocabulary|listening|speaking`), `level`, `order_index`, `unlock_threshold`
- **`questions`**: `id`, `section`, `question`, `options` (JSON array of 4 strings, or pipe-separated `A|B|C|D` in CSV), `correct_index` (`0..3`), `explanation`, `marks`, `is_placement` (`true|false`), `order_index`
- **`speaking_topics`**: `id`, `title`, `level`, `estimated_minutes`, `target_seconds`, `order_index`
- **`daily_challenges`**: `id` (`YYYY-MM-DD`), `prompt`, `instruction`
- **`pronounce_words`**: `id`, `word`, `phonetic`, `tip`, `example`, `order_index`
- **`premium_plans`**: `id`, `product_id`, `duration_label`, `price_label`, `price_inr`, `badge_label`, `order_index`, `is_active`
