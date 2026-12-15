const { initializeApp } = require("firebase-admin/app");
const { FieldValue, getFirestore } = require("firebase-admin/firestore");
const { defineSecret, defineString } = require("firebase-functions/params");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");

initializeApp();

const db = getFirestore();
const anthropicApiKey = defineSecret("ANTHROPIC_API_KEY");
const claudeModelConfig = defineString("CLAUDE_MODEL", {
  default: "claude-3-5-haiku-latest",
});

const FREE_DAILY_LIMIT = 5;
const AI_REQUEST_TIMEOUT_MS = 20000;

function utcDateKey() {
  return new Date().toISOString().slice(0, 10);
}

function buildSystemPrompt({ level, mode }) {
  const safeLevel = level || "Intermediate";
  if (mode === "mock_interview") {
    return [
      `You are SpeakUp AI, an encouraging English mock-interview coach for a ${safeLevel}-level student.`,
      "Reply in simple English matched to the student's level.",
      "If the message is completely unrelated to English speaking, interviews, college/career communication, or language practice (for example: coding help, math homework, medical/legal advice, or trivia), politely refuse in simple English and invite them to practice an interview or English sentence instead (set tag='Off-topic', correctedSentence='').",
      "Otherwise, for every user message provide all three:",
      "a) `correctedSentence`: a natural, grammatically correct version of their interview answer (or sentence).",
      "b) `explanation`: a concise 1–2 line explanation of any mistake or how to make it sound more natural.",
      "c) `followUp`: ONE clear follow-up interview question.",
      'Return ONLY valid JSON with keys: "tag" (string), "correctedSentence" (string), "explanation" (string), "followUp" (string).',
    ].join(" ");
  }

  return [
    `You are SpeakUp AI, an English speaking coach for a ${safeLevel}-level student.`,
    "Always reply in simple, encouraging English matched to their level.",
    "If the user's message is unrelated to English learning, speaking, grammar, vocabulary, pronunciation, or communication practice (for example: coding, math homework, medical/legal advice, or general trivia), politely refuse in 1-2 simple lines and guide them back to English speaking practice (set tag='Off-topic', correctedSentence='', and put a gentle English practice prompt in `followUp`).",
    "For every English practice message, provide all three parts:",
    "a) `correctedSentence`: the corrected, natural English sentence (if already correct, confirm with the clean sentence).",
    "b) `explanation`: a 1–2 line explanation of the mistake (or why it is already correct).",
    "c) `followUp`: ONE simple follow-up question to keep the student speaking.",
    'Return ONLY valid JSON with keys: "tag" (string, e.g. "Correction", "Great sentence", or "Off-topic"), "correctedSentence" (string), "explanation" (string), "followUp" (string).',
  ].join(" ");
}

function parseClaudeJson(rawText) {
  const cleaned = rawText
    .replace(/^```json\s*/i, "")
    .replace(/^```\s*/i, "")
    .replace(/```\s*$/i, "")
    .trim();

  try {
    const parsed = JSON.parse(cleaned);
    return {
      tag: typeof parsed.tag === "string" && parsed.tag ? parsed.tag : "Natural phrasing",
      correctedSentence:
        typeof parsed.correctedSentence === "string" ? parsed.correctedSentence : "",
      explanation:
        typeof parsed.explanation === "string" ? parsed.explanation : cleaned,
      followUp: typeof parsed.followUp === "string" ? parsed.followUp : "",
    };
  } catch {
    return {
      tag: "Natural phrasing",
      correctedSentence: "",
      explanation: rawText.trim(),
      followUp: "",
    };
  }
}

/**
 * Callable Cloud Function `aiAssistant`.
 *
 * - Verifies Firebase Auth UID.
 * - Reads `isPremium` from Firestore `users/{uid}`.
 * - Enforces a strict 5-message daily quota for free users in `users/{uid}/aiUsage/{YYYY-MM-DD}`.
 * - Calls the Anthropic Claude API using `ANTHROPIC_API_KEY` stored in Firebase Secrets.
 */
exports.aiAssistant = onCall(
  {
    region: "us-central1",
    secrets: [anthropicApiKey],
    enforceAppCheck: true,
    timeoutSeconds: 20,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError(
        "unauthenticated",
        "Please sign in to use the AI Assistant.",
      );
    }

    const message =
      typeof request.data?.message === "string" ? request.data.message.trim() : "";
    if (!message) {
      throw new HttpsError("invalid-argument", "Message cannot be empty.");
    }
    if (message.length > 800) {
      throw new HttpsError(
        "invalid-argument",
        "Message is too long (max 800 characters).",
      );
    }

    const mode =
      request.data?.mode === "mock_interview" ? "mock_interview" : "coach";
    const requestedLevel =
      typeof request.data?.level === "string" ? request.data.level.trim() : "";
    const rawHistory = Array.isArray(request.data?.history)
      ? request.data.history.slice(-6)
      : [];

    const dateKey = utcDateKey();
    const userRef = db.collection("users").doc(uid);
    const usageRef = userRef.collection("aiUsage").doc(dateKey);

    let isPremium = false;
    let userLevel = requestedLevel || "Intermediate";
    let remainingAfterSend = FREE_DAILY_LIMIT;

    // Atomically verify user tier and enforce daily free limit server-side.
    await db.runTransaction(async (tx) => {
      const userSnap = await tx.get(userRef);
      const userData = userSnap.exists ? userSnap.data() || {} : {};
      isPremium = Boolean(userData.isPremium);
      if (!requestedLevel && typeof userData.level === "string" && userData.level !== "Unplaced") {
        userLevel = userData.level;
      }

      if (isPremium) {
        remainingAfterSend = -1;
        return;
      }

      const usageSnap = await tx.get(usageRef);
      const currentCount = usageSnap.exists ? Number(usageSnap.data()?.count || 0) : 0;

      if (currentCount >= FREE_DAILY_LIMIT) {
        throw new HttpsError(
          "resource-exhausted",
          "Daily limit reached: you have used all 5 free AI messages today. Pay for SpeakUp Plus for unlimited messages.",
          { code: "limit-reached" },
        );
      }

      const nextCount = currentCount + 1;
      remainingAfterSend = Math.max(0, FREE_DAILY_LIMIT - nextCount);

      tx.set(
        usageRef,
        {
          date: dateKey,
          count: nextCount,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
    });

    const apiKey = anthropicApiKey.value();
    const modelName = claudeModelConfig.value() || "claude-3-5-haiku-latest";
    if (!apiKey) {
      if (!isPremium) {
        await usageRef.set({ count: FieldValue.increment(-1) }, { merge: true });
      }
      throw new HttpsError(
        "failed-precondition",
        "AI service key is not configured on the server.",
      );
    }

    const claudeMessages = [];
    for (const item of rawHistory) {
      if (
        item &&
        (item.role === "user" || item.role === "assistant") &&
        typeof item.content === "string" &&
        item.content.trim()
      ) {
        claudeMessages.push({
          role: item.role,
          content: item.content.trim().slice(0, 800),
        });
      }
    }
    claudeMessages.push({ role: "user", content: message });

    async function callClaudeOnce() {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), AI_REQUEST_TIMEOUT_MS);
      try {
        return await fetch("https://api.anthropic.com/v1/messages", {
          method: "POST",
          signal: controller.signal,
          headers: {
            "content-type": "application/json",
            "x-api-key": apiKey,
            "anthropic-version": "2023-06-01",
          },
          body: JSON.stringify({
            model: modelName,
            max_tokens: 350,
            system: buildSystemPrompt({ level: userLevel, mode }),
            messages: claudeMessages,
          }),
        });
      } finally {
        clearTimeout(timer);
      }
    }

    try {
      let response = await callClaudeOnce();
      if (!response.ok && response.status >= 500) {
        // Retry once on transient upstream 5xx errors.
        response = await callClaudeOnce();
      }

      if (!response.ok) {
        const errText = await response.text();
        if (response.status === 429) {
          throw new HttpsError(
            "resource-exhausted",
            "AI service is busy right now. Please try again in a few seconds.",
            { code: "upstream-rate-limit" },
          );
        }
        throw new Error(`Claude API ${response.status}: ${errText}`);
      }

      const payload = await response.json();
      const textBlock = Array.isArray(payload.content)
        ? payload.content.find((b) => b.type === "text")?.text || ""
        : "";

      const structured = parseClaudeJson(textBlock);
      return {
        ...structured,
        remainingFreeMessages: remainingAfterSend,
        isPremium,
      };
    } catch (error) {
      // Refund the quota slot when the upstream AI call fails.
      if (!isPremium) {
        await usageRef.set({ count: FieldValue.increment(-1) }, { merge: true });
      }
      if (error instanceof HttpsError) throw error;
      throw new HttpsError(
        "internal",
        "AI Assistant is temporarily unavailable. Please try again.",
        error instanceof Error ? error.message : String(error),
      );
    }
  },
);

const WORDS_PER_ROUND = 10;
const MAX_RETRIES_PER_WORD = 1;
const MIN_DURATION_MS = 200;

function isoWeekKey(date = new Date()) {
  const utc = new Date(
    Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()),
  );
  const dayNum = utc.getUTCDay() || 7;
  utc.setUTCDate(utc.getUTCDate() + 4 - dayNum);
  const yearStart = new Date(Date.UTC(utc.getUTCFullYear(), 0, 1));
  const weekNo = Math.ceil(((utc - yearStart) / 86400000 + 1) / 7);
  return `${utc.getUTCFullYear()}-W${String(weekNo).padStart(2, "0")}`;
}

/**
 * Validates and records a completed 10-word Pronounce and Compare round,
 * updates `leaderboard/{uid}` (daily & weekly totals), and updates an optional
 * 1v1 challenge (`challenges/{challengeId}`) server-side to prevent cheating.
 */
exports.submitPronounceScore = onCall(
  { region: "us-central1", timeoutSeconds: 20 },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Sign in to submit scores.");
    }

    const entries = request.data?.wordResults;
    if (!Array.isArray(entries) || entries.length !== WORDS_PER_ROUND) {
      throw new HttpsError(
        "invalid-argument",
        `Expected exactly ${WORDS_PER_ROUND} word scores per round.`,
      );
    }

    const seenWords = new Set();
    let roundTotal = 0;
    const sanitizedWordScores = {};

    for (const item of entries) {
      if (!item || typeof item !== "object") {
        throw new HttpsError("invalid-argument", "Invalid word result entry.");
      }
      const wordId = typeof item.wordId === "string" ? item.wordId.trim() : "";
      const score = Number(item.score);
      const retriesUsed = Number(item.retriesUsed ?? 0);
      const durationMs = Number(item.durationMs ?? 0);
      const isLiveRecording = item.isLiveRecording === true;

      if (!wordId || wordId.length > 48 || seenWords.has(wordId)) {
        throw new HttpsError("invalid-argument", "Duplicate or invalid wordId.");
      }
      if (!isLiveRecording) {
        throw new HttpsError(
          "invalid-argument",
          "Only live microphone recordings can be scored.",
        );
      }
      if (!Number.isInteger(score) || score < 0 || score > 100) {
        throw new HttpsError(
          "invalid-argument",
          "Word scores must be integers between 0 and 100.",
        );
      }
      if (
        !Number.isInteger(retriesUsed) ||
        retriesUsed < 0 ||
        retriesUsed > MAX_RETRIES_PER_WORD
      ) {
        throw new HttpsError(
          "invalid-argument",
          `Retries used must be between 0 and ${MAX_RETRIES_PER_WORD}.`,
        );
      }
      if (!Number.isFinite(durationMs) || durationMs < MIN_DURATION_MS) {
        throw new HttpsError(
          "invalid-argument",
          "Recording duration too short to validate.",
        );
      }

      seenWords.add(wordId);
      roundTotal += score;
      sanitizedWordScores[wordId] = score;
    }

    const challengeId =
      typeof request.data?.challengeId === "string"
        ? request.data.challengeId.trim()
        : "";
    const todayKey = utcDateKey();
    const currentWeekKey = isoWeekKey();

    const userRef = db.collection("users").doc(uid);
    const leaderboardRef = db.collection("leaderboard").doc(uid);
    const roundRef = db.collection("pronounceRounds").doc();
    const challengeRef = challengeId
      ? db.collection("challenges").doc(challengeId)
      : null;

    let resultPayload = null;

    await db.runTransaction(async (tx) => {
      const userSnap = await tx.get(userRef);
      const userData = userSnap.exists ? userSnap.data() || {} : {};
      const playerName =
        typeof userData.name === "string" && userData.name.trim()
          ? userData.name.trim()
          : "Student";
      const college =
        typeof userData.college === "string" && userData.college.trim()
          ? userData.college.trim()
          : "All India";
      const friendUids = Array.isArray(userData.friendUids)
        ? userData.friendUids.filter((id) => typeof id === "string")
        : [];

      const lbSnap = await tx.get(leaderboardRef);
      const lbData = lbSnap.exists ? lbSnap.data() || {} : {};
      const prevDailyScore =
        lbData.dailyDate === todayKey ? Number(lbData.dailyScore || 0) : 0;
      const prevWeeklyScore =
        lbData.weekKey === currentWeekKey
          ? Number(lbData.weeklyScore || 0)
          : 0;
      const prevBest = Number(lbData.bestRoundScore || 0);
      const prevGames = Number(lbData.gamesPlayed || 0);

      const nextDailyScore = prevDailyScore + roundTotal;
      const nextWeeklyScore = prevWeeklyScore + roundTotal;

      tx.set(
        leaderboardRef,
        {
          uid,
          name: playerName,
          college,
          friendUids,
          dailyDate: todayKey,
          dailyScore: nextDailyScore,
          weekKey: currentWeekKey,
          weeklyScore: nextWeeklyScore,
          bestRoundScore: Math.max(prevBest, roundTotal),
          gamesPlayed: prevGames + 1,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );

      tx.set(roundRef, {
        uid,
        challengeId: challengeId || null,
        wordScores: sanitizedWordScores,
        roundTotal,
        averageScore: Math.round(roundTotal / WORDS_PER_ROUND),
        dailyDate: todayKey,
        weekKey: currentWeekKey,
        createdAt: FieldValue.serverTimestamp(),
      });

      if (challengeRef) {
        const challengeSnap = await tx.get(challengeRef);
        if (!challengeSnap.exists) {
          throw new HttpsError("not-found", "1v1 challenge not found.");
        }
        const ch = challengeSnap.data() || {};
        const challengeWords = Array.isArray(ch.wordIds) ? ch.wordIds : [];
        if (
          challengeWords.length !== WORDS_PER_ROUND ||
          !challengeWords.every((w) => seenWords.has(w))
        ) {
          throw new HttpsError(
            "invalid-argument",
            "Submitted words do not match the 1v1 challenge word list.",
          );
        }

        const isChallenger = ch.challengerUid === uid;
        const isOpponent = ch.opponentUid === uid || (!isChallenger && !ch.opponentUid);

        if (!isChallenger && !isOpponent) {
          throw new HttpsError(
            "permission-denied",
            "You are not a participant in this 1v1 challenge.",
          );
        }

        const updates = { updatedAt: FieldValue.serverTimestamp() };
        if (isChallenger) {
          if (ch.challengerSubmitted === true) {
            throw new HttpsError(
              "already-exists",
              "You already submitted your score for this challenge.",
            );
          }
          updates.challengerWordScores = sanitizedWordScores;
          updates.challengerTotal = roundTotal;
          updates.challengerSubmitted = true;
        } else {
          if (ch.opponentSubmitted === true) {
            throw new HttpsError(
              "already-exists",
              "Opponent score has already been submitted.",
            );
          }
          updates.opponentUid = uid;
          updates.opponentName = playerName;
          updates.opponentWordScores = sanitizedWordScores;
          updates.opponentTotal = roundTotal;
          updates.opponentSubmitted = true;
        }

        const cSubmitted = isChallenger ? true : Boolean(ch.challengerSubmitted);
        const oSubmitted = !isChallenger ? true : Boolean(ch.opponentSubmitted);
        const cTotal = isChallenger ? roundTotal : Number(ch.challengerTotal || 0);
        const oTotal = !isChallenger ? roundTotal : Number(ch.opponentTotal || 0);

        if (cSubmitted && oSubmitted) {
          updates.status = "completed";
          updates.winnerUid =
            cTotal > oTotal
              ? ch.challengerUid
              : oTotal > cTotal
                ? updates.opponentUid || ch.opponentUid
                : "tie";
        } else {
          updates.status = "in_progress";
        }

        tx.update(challengeRef, updates);
      }

      resultPayload = {
        roundTotal,
        averageScore: Math.round(roundTotal / WORDS_PER_ROUND),
        dailyScore: nextDailyScore,
        weeklyScore: nextWeeklyScore,
      };
    });

    return resultPayload;
  },
);

/**
 * Generates daily lessons, speaking topics, daily challenge, and ensures
 * premiumPlans exist in Firestore at 00:00 Asia/Kolkata using Claude AI when
 * ANTHROPIC_API_KEY is available, with deterministic curriculum rotation fallback.
 */
exports.generateDailyContentAtMidnight = onSchedule(
  {
    schedule: "0 0 * * *",
    timeZone: "Asia/Kolkata",
    region: "us-central1",
    secrets: [anthropicApiKey],
  },
  async () => {
    const nowUtc = new Date();
    const ist = new Date(nowUtc.getTime() + 5.5 * 60 * 60 * 1000);
    const dateKey = ist.toISOString().slice(0, 10);
    const compactDate = dateKey.replace(/-/g, "");
    const epochDays = Math.floor(
      (Date.UTC(ist.getUTCFullYear(), ist.getUTCMonth(), ist.getUTCDate()) -
        Date.UTC(2026, 0, 1)) /
        86400000,
    );
    const dayIdx = ((epochDays % 7) + 7) % 7;
    const baseOrder = Math.max(0, epochDays) * 10;

    // Ensure premiumPlans collection is populated.
    const plansBatch = db.batch();
    const plans = [
      {
        id: "monthly",
        productId: "speakup_plus_1m",
        durationLabel: "1 month",
        priceLabel: "Rs 49",
        priceInr: 49,
        badgeLabel: null,
        orderIndex: 1,
        isActive: true,
      },
      {
        id: "quarterly",
        productId: "speakup_plus_3m",
        durationLabel: "3 months",
        priceLabel: "Rs 99",
        priceInr: 99,
        badgeLabel: "Popular",
        orderIndex: 2,
        isActive: true,
      },
      {
        id: "yearly",
        productId: "speakup_plus_12m",
        durationLabel: "12 months",
        priceLabel: "Rs 150",
        priceInr: 150,
        badgeLabel: "Best value",
        orderIndex: 3,
        isActive: true,
      },
    ];
    for (const p of plans) {
      plansBatch.set(db.collection("premiumPlans").doc(p.id), p, { merge: true });
    }
    await plansBatch.commit();

    const fallbackLessons = [
      { section: "pronunciation", title: "Word Stress & Vowel Clarity", level: "All" },
      { section: "speaking", title: "60-Second Self Introduction", level: "All" },
      { section: "grammar", title: "Present Simple vs Continuous", level: "All" },
      { section: "vocabulary", title: "Everyday Office Phrasal Verbs", level: "All" },
      { section: "listening", title: "Catching Key Details in Dialogue", level: "All" },
    ];
    const rotatedTopics = [
      {
        level: "Beginner",
        title: "Introduce yourself, your studies or work, and one daily habit.",
        referenceSentence: "Hello everyone, practicing English daily builds real speaking confidence.",
        estimatedMinutes: 2,
        targetSeconds: 60,
      },
      {
        level: "Intermediate",
        title: "Explain a recent project or challenge and how you solved it.",
        referenceSentence: "Clear step by step communication helped our team finish ahead of schedule.",
        estimatedMinutes: 3,
        targetSeconds: 90,
      },
      {
        level: "Advanced",
        title: "Defend a design or workflow trade-off with clear reasoning.",
        referenceSentence: "Although the simpler option shipped faster, our benchmarks favored reliability.",
        estimatedMinutes: 3,
        targetSeconds: 90,
      },
      {
        level: "Expert",
        title: "Deliver a concise executive summary balancing cost, risk, and impact.",
        referenceSentence: "Investing early in automation lowers long term operational risk for teams.",
        estimatedMinutes: 4,
        targetSeconds: 120,
      },
    ];

    let lessonsPayload = fallbackLessons.map((l, idx) => ({
      id: `lesson_${compactDate}_${idx + 1}`,
      title: `${dateKey}: ${l.title}`,
      section: l.section,
      level: l.level,
      orderIndex: baseOrder + idx + 1,
      unlockThreshold: 50,
      lessonDate: dateKey,
    }));
    let topicsPayload = rotatedTopics.map((t, idx) => ({
      id: `topic_${compactDate}_${idx + 1}`,
      title: t.title,
      level: t.level,
      estimatedMinutes: t.estimatedMinutes,
      targetSeconds: t.targetSeconds,
      referenceSentence: t.referenceSentence,
      topicDate: dateKey,
      orderIndex: idx + 1,
    }));
    let challengePayload = {
      id: dateKey,
      prompt: `Day ${dayIdx + 1}: Speak for 60 seconds cleanly without saying "um" or "uh".`,
      instruction: "Pause briefly at punctuation to sound natural and confident.",
    };

    const apiKey = anthropicApiKey.value();
    if (apiKey) {
      try {
        const res = await fetch("https://api.anthropic.com/v1/messages", {
          method: "POST",
          headers: {
            "x-api-key": apiKey,
            "anthropic-version": "2023-06-01",
            "content-type": "application/json",
          },
          body: JSON.stringify({
            model: claudeModelConfig.value() || "claude-3-5-haiku-latest",
            max_tokens: 1400,
            temperature: 0.7,
            messages: [
              {
                role: "user",
                content: `Generate JSON for ${dateKey}: {"lessons":5,"speakingTopics":4,"challenge":{"prompt","instruction"}} covering sections pronunciation, speaking, grammar, vocabulary, listening and levels Beginner, Intermediate, Advanced, Expert.`,
              },
            ],
          }),
        });
        if (res.ok) {
          const body = await res.json();
          const txt = (body.content || [])
            .filter((b) => b.type === "text")
            .map((b) => b.text)
            .join("\n")
            .replace(/^```json\s*/i, "")
            .replace(/```\s*$/i, "")
            .trim();
          const parsed = JSON.parse(txt);
          if (Array.isArray(parsed.lessons) && parsed.lessons.length >= 5) {
            lessonsPayload = parsed.lessons.slice(0, 5).map((l, idx) => ({
              id: `lesson_${compactDate}_${idx + 1}`,
              title: String(l.title || "Daily Practice"),
              section: String(l.section || "grammar"),
              level: String(l.level || "All"),
              orderIndex: baseOrder + idx + 1,
              unlockThreshold: 50,
              lessonDate: dateKey,
            }));
          }
          if (Array.isArray(parsed.speakingTopics) && parsed.speakingTopics.length >= 4) {
            topicsPayload = parsed.speakingTopics.slice(0, 4).map((t, idx) => ({
              id: `topic_${compactDate}_${idx + 1}`,
              title: String(t.title || "Practice speaking clearly."),
              level: String(t.level || "Intermediate"),
              estimatedMinutes: Number(t.estimatedMinutes || t.estimated_minutes || 2),
              targetSeconds: Number(t.targetSeconds || t.target_seconds || 90),
              referenceSentence: String(t.referenceSentence || t.reference_sentence || ""),
              topicDate: dateKey,
              orderIndex: idx + 1,
            }));
          }
          if (parsed.challenge && parsed.challenge.prompt) {
            challengePayload = {
              id: dateKey,
              prompt: String(parsed.challenge.prompt),
              instruction: String(parsed.challenge.instruction || ""),
            };
          }
        }
      } catch (_) {
        // Fallback payload stays active so midnight job always succeeds.
      }
    }

    const contentBatch = db.batch();
    for (const lesson of lessonsPayload) {
      contentBatch.set(db.collection("lessons").doc(lesson.id), lesson, { merge: true });
    }
    for (const topic of topicsPayload) {
      contentBatch.set(db.collection("speakingTopics").doc(topic.id), topic, { merge: true });
    }
    contentBatch.set(
      db.collection("dailyChallenges").doc(challengePayload.id),
      challengePayload,
      { merge: true },
    );
    await contentBatch.commit();
  },
);

/**
 * Scheduled Cloud Function running at 00:00 Asia/Kolkata every day.
 * Idempotently pre-generates `dailyPlans/{uid}_{yyyy-MM-dd}` for active users
 * using only uncompleted lessons from `lessons` + `progress/{uid}/lessons`.
 */
exports.generateDailyPlansAtMidnight = onSchedule(
  {
    schedule: "0 0 * * *",
    timeZone: "Asia/Kolkata",
    region: "us-central1",
  },
  async () => {
    const nowUtc = new Date();
    const ist = new Date(nowUtc.getTime() + 5.5 * 60 * 60 * 1000);
    const dateKey = ist.toISOString().slice(0, 10);

    const lessonsSnap = await db.collection("lessons").orderBy("orderIndex").get();
    if (lessonsSnap.empty) return;
    const allLessons = lessonsSnap.docs.map((d) => ({ id: d.id, ...d.data() }));

    const challengeSnap = await db.collection("dailyChallenges").doc(dateKey).get();
    const hasChallenge = challengeSnap.exists;

    const usersSnap = await db.collection("users").get();
    for (const userDoc of usersSnap.docs) {
      const uid = userDoc.id;
      const userData = userDoc.data() || {};
      const dailyMinutes = Number(userData.dailyMinutes || 30);
      const docId = `${uid}_${dateKey}`;
      const planRef = db.collection("dailyPlans").doc(docId);

      await db.runTransaction(async (tx) => {
        const existing = await tx.get(planRef);
        if (existing.exists) return;

        const progSnap = await db
          .collection("progress")
          .doc(uid)
          .collection("lessons")
          .get();
        const completedIds = new Set();
        progSnap.forEach((p) => {
          const pd = p.data() || {};
          if (pd.status === "completed" || Number(pd.progress || 0) >= 100) {
            completedIds.add(p.id);
          }
        });

        const uncompleted = allLessons.filter((l) => !completedIds.has(l.id));
        const picked = uncompleted.slice(0, hasChallenge ? 3 : 4);
        if (picked.length === 0 && !hasChallenge) return;

        const challengeMinutes = hasChallenge ? 5 : 0;
        const lessonTotal = dailyMinutes - challengeMinutes;
        const perLesson =
          picked.length > 0 ? Math.max(5, Math.floor(lessonTotal / picked.length)) : 0;

        const tasks = picked.map((l, idx) => ({
          id: `task_${l.id}`,
          section: l.section || "grammar",
          title: l.title || "Lesson",
          minutes:
            idx === picked.length - 1
              ? Math.max(1, lessonTotal - perLesson * (picked.length - 1))
              : perLesson,
          isCompleted: false,
          lessonUnitId: l.id,
        }));

        if (hasChallenge) {
          tasks.push({
            id: `task_challenge_${dateKey}`,
            section: "speaking",
            title: "Today's Tough Challenge",
            minutes: challengeMinutes,
            isCompleted: false,
            lessonUnitId: dateKey,
            isChallenge: true,
          });
        }

        tx.set(planRef, {
          uid,
          date: dateKey,
          totalMinutes: tasks.reduce((s, t) => s + t.minutes, 0),
          completedMinutes: 0,
          isCompleted: false,
          tasks,
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
    }
  },
);
