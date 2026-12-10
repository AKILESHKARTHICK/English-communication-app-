# SpeakUp Admin Data Seeder

Imports your real curriculum, questions, challenges, pronunciation words, and subscription plans into Supabase from JSON or CSV files using `SUPABASE_URL` and `SUPABASE_SECRET_KEY` from `.env`.

## Prerequisites

1. Run `supabase/schema.sql` in your Supabase Dashboard **SQL Editor**.
2. Ensure `.env` has `SUPABASE_URL` and `SUPABASE_SECRET_KEY`.

## Import Command

```bash
node tools/seed_supabase.mjs --table <table_name> --file <path/to/data.json|csv>
```

Supported `--table` values and expected fields:

- **`lessons`**: `id`, `title`, `section` (`pronunciation|grammar|vocabulary|listening|speaking`), `order_index`, `unlock_threshold`
- **`questions`**: `id`, `section`, `question`, `options` (JSON array of 4 strings, or pipe-separated `A|B|C|D` in CSV), `correct_index` (`0..3`), `explanation`, `marks`, `is_placement` (`true|false`), `order_index`
- **`speaking_topics`**: `id`, `title`, `level`, `estimated_minutes`, `target_seconds`, `order_index`
- **`daily_challenges`**: `id` (`YYYY-MM-DD`), `prompt`, `instruction`
- **`pronounce_words`**: `id`, `word`, `phonetic`, `tip`, `example`, `order_index`
- **`premium_plans`**: `id`, `product_id`, `duration_label`, `price_label`, `price_inr`, `badge_label`, `order_index`, `is_active`
