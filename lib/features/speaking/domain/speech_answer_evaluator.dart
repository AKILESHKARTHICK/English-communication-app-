import 'dart:math' as math;

/// Alignment status of a single expected or heard word.
enum WordAlignmentStatus {
  correct,
  wrong,
  missing,
  extra;
}

/// Result for an individual aligned word in [SpeechAnswerEvaluation].
class WordAlignmentResult {
  const WordAlignmentResult({
    required this.status,
    this.expectedWord,
    this.heardWord,
  });

  final WordAlignmentStatus status;
  final String? expectedWord;
  final String? heardWord;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'status': status.name,
        if (expectedWord != null) 'expectedWord': expectedWord,
        if (heardWord != null) 'heardWord': heardWord,
      };
}

/// Complete answer comparison output produced by [SpeechAnswerEvaluator].
class SpeechAnswerEvaluation {
  const SpeechAnswerEvaluation({
    required this.expectedText,
    required this.recognizedText,
    required this.normalizedExpectedWords,
    required this.normalizedRecognizedWords,
    required this.wordResults,
    required this.accuracyPercentage,
    required this.fluencyScore,
    required this.wordsPerMinute,
    required this.pauseCount,
    required this.fillerWordCount,
    required this.correctCount,
    required this.wrongCount,
    required this.missingCount,
    required this.extraCount,
  });

  final String expectedText;
  final String recognizedText;
  final List<String> normalizedExpectedWords;
  final List<String> normalizedRecognizedWords;
  final List<WordAlignmentResult> wordResults;
  final int accuracyPercentage;
  final int fluencyScore;
  final double wordsPerMinute;
  final int pauseCount;
  final int fillerWordCount;
  final int correctCount;
  final int wrongCount;
  final int missingCount;
  final int extraCount;

  /// Words missed or misspoken from the expected sentence.
  List<String> get wordsToPractice => wordResults
      .where(
        (w) =>
            w.status == WordAlignmentStatus.wrong ||
            w.status == WordAlignmentStatus.missing,
      )
      .map((w) => w.expectedWord ?? '')
      .where((w) => w.isNotEmpty)
      .toList(growable: false);
}

/// Compares ASR recognized speech against expected reference sentences or single
/// practice words.
///
/// NOTE: `speech_to_text` returns recognized words rather than acoustic phoneme
/// likelihoods, so this evaluator verifies word accuracy, omissions/insertions,
/// speaking rate, pauses, and filler usage rather than phoneme acoustics.
abstract final class SpeechAnswerEvaluator {
  static const Set<String> fillerWords = <String>{
    'um',
    'uh',
    'uhm',
    'erm',
    'ah',
    'like',
  };

  static const Map<String, String> _contractions = <String, String>{
    "i'm": 'i am',
    "you're": 'you are',
    "we're": 'we are',
    "they're": 'they are',
    "he's": 'he is',
    "she's": 'she is',
    "it's": 'it is',
    "that's": 'that is',
    "there's": 'there is',
    "what's": 'what is',
    "who's": 'who is',
    "where's": 'where is',
    "i've": 'i have',
    "you've": 'you have',
    "we've": 'we have',
    "they've": 'they have',
    "i'll": 'i will',
    "you'll": 'you will',
    "he'll": 'he will',
    "she'll": 'she will',
    "we'll": 'we will',
    "they'll": 'they will',
    "i'd": 'i would',
    "you'd": 'you would',
    "he'd": 'he would',
    "she'd": 'she would',
    "we'd": 'we would',
    "they'd": 'they would',
    "don't": 'do not',
    "doesn't": 'does not',
    "didn't": 'did not',
    "can't": 'cannot',
    "couldn't": 'could not',
    "won't": 'will not',
    "wouldn't": 'would not',
    "shouldn't": 'should not',
    "isn't": 'is not',
    "aren't": 'are not',
    "wasn't": 'was not',
    "weren't": 'were not',
    "haven't": 'have not',
    "hasn't": 'has not',
    "hadn't": 'had not',
    "mustn't": 'must not',
    "let's": 'let us',
  };

  static const Map<String, String> _ordinalDigits = <String, String>{
    '1st': 'first',
    '2nd': 'second',
    '3rd': 'third',
    '4th': 'fourth',
    '5th': 'fifth',
    '6th': 'sixth',
    '7th': 'seventh',
    '8th': 'eight',
    '9th': 'ninth',
    '10th': 'tenth',
    '11th': 'eleventh',
    '12th': 'twelfth',
    '13th': 'thirteenth',
    '14th': 'fourteenth',
    '15th': 'fifteenth',
    '16th': 'sixteenth',
    '17th': 'seventeenth',
    '18th': 'eighteenth',
    '19th': 'nineteenth',
    '20th': 'twentieth',
  };

  /// Valid single-word equivalence groups covering homophones and UK/US
  /// spelling variants so ASR ambiguity never unfairly marks a user wrong.
  static const List<Set<String>> _equivalentWordGroups = <Set<String>>[
    {'color', 'colour'},
    {'favorite', 'favourite'},
    {'practice', 'practise'},
    {'program', 'programme'},
    {'center', 'centre'},
    {'theater', 'theatre'},
    {'organize', 'organise'},
    {'realize', 'realise'},
    {'analyze', 'analyse'},
    {'defense', 'defence'},
    {'license', 'licence'},
    {'traveled', 'travelled'},
    {'canceled', 'cancelled'},
    {'gray', 'grey'},
    {'theater', 'theatre'},
    {'honor', 'honour'},
    {'labor', 'labour'},
    {'neighbor', 'neighbour'},
    {'catalog', 'catalogue'},
    {'dialog', 'dialogue'},
    {'to', 'too', 'two'},
    {'their', 'there'},
    {'hear', 'here'},
    {'know', 'no'},
    {'write', 'right', 'rite'},
    {'one', 'won'},
    {'sun', 'son'},
    {'sea', 'see'},
    {'flower', 'flour'},
    {'knight', 'night'},
    {'weather', 'whether'},
    {'peace', 'piece'},
    {'pair', 'pear', 'pare'},
    {'wait', 'weight'},
    {'wear', 'where'},
    {'weak', 'week'},
    {'steal', 'steel'},
    {'sale', 'sail'},
    {'mail', 'male'},
    {'plain', 'plane'},
    {'passed', 'past'},
    {'road', 'rode'},
    {'made', 'maid'},
    {'meat', 'meet'},
    {'hour', 'our'},
    {'ate', 'eight'},
    {'blue', 'blew'},
    {'buy', 'bye', 'by'},
    {'cent', 'sent', 'scent'},
    {'sweet', 'suite'},
    {'wood', 'would'},
    {'principal', 'principle'},
    {'stationary', 'stationery'},
    {'break', 'brake'},
    {'role', 'roll'},
    {'sew', 'so', 'sow'},
    {'some', 'sum'},
    {'stair', 'stare'},
    {'tail', 'tale'},
    {'tea', 'tee'},
    {'through', 'threw'},
    {'throne', 'thrown'},
    {'aloud', 'allowed'},
    {'bare', 'bear'},
    {'bored', 'board'},
    {'cell', 'sell'},
    {'dear', 'deer'},
    {'fair', 'fare'},
    {'feat', 'feet'},
    {'forth', 'fourth'},
    {'heal', 'heel'},
    {'hole', 'whole'},
    {'not', 'knot'},
    {'peak', 'peek'},
    {'rain', 'reign', 'rein'},
    {'scene', 'seen'},
    {'for', 'four'},
  ];

  static final Map<String, Set<String>> _equivalenceLookup =
      _buildEquivalenceLookup();

  static Map<String, Set<String>> _buildEquivalenceLookup() {
    final map = <String, Set<String>>{};
    for (final group in _equivalentWordGroups) {
      for (final word in group) {
        map.putIfAbsent(word, () => <String>{}).addAll(group);
      }
    }
    return map;
  }

  /// Normalizes [input] into lowercase canonical words:
  /// - expands English contractions
  /// - converts digits & common ordinals into spoken number words
  /// - removes punctuation
  static List<String> normalizeToWords(String input) {
    if (input.trim().isEmpty) return const <String>[];

    var text = input
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('`', "'");

    for (final entry in _contractions.entries) {
      text = text.replaceAll(
        RegExp('\\b${RegExp.escape(entry.key)}\\b'),
        entry.value,
      );
    }

    // Remove remaining possessive "'s" or punctuation.
    text = text.replaceAll("'s", '');
    text = text.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');

    final rawTokens = text
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final normalized = <String>[];
    for (final token in rawTokens) {
      final ord = _ordinalDigits[token];
      if (ord != null) {
        normalized.add(ord);
        continue;
      }
      final numValue = int.tryParse(token);
      if (numValue != null && numValue >= 0 && numValue <= 9999) {
        normalized.addAll(_numberToWords(numValue));
        continue;
      }
      normalized.add(token);
    }

    return normalized;
  }

  static List<String> _numberToWords(int n) {
    const ones = <String>[
      'zero',
      'one',
      'two',
      'three',
      'four',
      'five',
      'six',
      'seven',
      'eight',
      'nine',
      'ten',
      'eleven',
      'twelve',
      'thirteen',
      'fourteen',
      'fifteen',
      'sixteen',
      'seventeen',
      'eighteen',
      'nineteen',
    ];
    const tens = <String>[
      '',
      '',
      'twenty',
      'thirty',
      'forty',
      'fifty',
      'sixty',
      'seventy',
      'eighty',
      'ninety',
    ];

    if (n < 20) return <String>[ones[n]];
    if (n < 100) {
      final t = tens[n ~/ 10];
      final rem = n % 10;
      return rem == 0 ? <String>[t] : <String>[t, ones[rem]];
    }
    if (n < 1000) {
      final result = <String>[ones[n ~/ 100], 'hundred'];
      final rem = n % 100;
      if (rem > 0) result.addAll(_numberToWords(rem));
      return result;
    }
    final result = <String>[..._numberToWords(n ~/ 1000), 'thousand'];
    final rem = n % 1000;
    if (rem > 0) result.addAll(_numberToWords(rem));
    return result;
  }

  /// Returns `true` when [a] and [b] match directly or belong to an accepted
  /// homophone / US-UK spelling equivalence group.
  static bool areWordsEquivalent(String a, String b) {
    final normA = normalizeToWords(a);
    final normB = normalizeToWords(b);
    if (normA.isEmpty || normB.isEmpty) return false;
    final tokenA = normA.join(' ');
    final tokenB = normB.join(' ');
    if (tokenA == tokenB) return true;
    final equiv = _equivalenceLookup[tokenA];
    return equiv != null && equiv.contains(tokenB);
  }

  /// Evaluates single-word practice allowing homophones/US-UK variants and
  /// handling transcripts containing extra leading/trailing filler.
  static bool isSingleWordAccepted({
    required String expectedWord,
    required String recognizedText,
  }) {
    final expectedTokens = normalizeToWords(expectedWord);
    final heardTokens = normalizeToWords(recognizedText);
    if (expectedTokens.isEmpty || heardTokens.isEmpty) return false;
    final targetJoined = expectedTokens.join(' ');
    if (heardTokens.join(' ') == targetJoined) return true;
    for (final token in heardTokens) {
      if (areWordsEquivalent(targetJoined, token)) return true;
    }
    return false;
  }

  /// Compares [recognizedText] against [expectedText] using word-level edit
  /// distance (Levenshtein dynamic programming) and computes fluency from WPM,
  /// pauses, and filler words.
  static SpeechAnswerEvaluation evaluate({
    required String expectedText,
    required String recognizedText,
    int durationSeconds = 1,
    int pauseCount = 0,
  }) {
    final expected = normalizeToWords(expectedText);
    final recognizedRaw = normalizeToWords(recognizedText);

    var fillerCount = 0;
    for (final w in recognizedRaw) {
      if (fillerWords.contains(w)) {
        fillerCount += 1;
      }
    }

    final safeDuration = durationSeconds <= 0 ? 1 : durationSeconds;
    final wpm = recognizedRaw.isEmpty
        ? 0.0
        : recognizedRaw.length / (safeDuration / 60.0);

    final m = expected.length;
    final n = recognizedRaw.length;

    if (n == 0) {
      final results = expected
          .map(
            (w) => WordAlignmentResult(
              status: WordAlignmentStatus.missing,
              expectedWord: w,
            ),
          )
          .toList(growable: false);
      return SpeechAnswerEvaluation(
        expectedText: expectedText,
        recognizedText: recognizedText,
        normalizedExpectedWords: expected,
        normalizedRecognizedWords: recognizedRaw,
        wordResults: results,
        accuracyPercentage: 0,
        fluencyScore: 0,
        wordsPerMinute: 0,
        pauseCount: pauseCount,
        fillerWordCount: 0,
        correctCount: 0,
        wrongCount: 0,
        missingCount: expected.length,
        extraCount: 0,
      );
    }

    // DP edit distance table on word arrays.
    final dp = List<List<int>>.generate(
      m + 1,
      (_) => List<int>.filled(n + 1, 0),
    );
    for (var i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      dp[0][j] = j;
    }

    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        final match = areWordsEquivalent(expected[i - 1], recognizedRaw[j - 1]);
        final subCost = match ? 0 : 1;
        dp[i][j] = math.min(
          dp[i - 1][j - 1] + subCost,
          math.min(dp[i - 1][j] + 1, dp[i][j - 1] + 1),
        );
      }
    }

    // Backtrace alignment from (m, n) -> (0, 0).
    final reversed = <WordAlignmentResult>[];
    var i = m;
    var j = n;
    while (i > 0 || j > 0) {
      if (i > 0 && j > 0) {
        final match = areWordsEquivalent(expected[i - 1], recognizedRaw[j - 1]);
        final subCost = match ? 0 : 1;
        if (dp[i][j] == dp[i - 1][j - 1] + subCost) {
          reversed.add(
            WordAlignmentResult(
              status: match
                  ? WordAlignmentStatus.correct
                  : WordAlignmentStatus.wrong,
              expectedWord: expected[i - 1],
              heardWord: recognizedRaw[j - 1],
            ),
          );
          i -= 1;
          j -= 1;
          continue;
        }
      }
      if (i > 0 && dp[i][j] == dp[i - 1][j] + 1) {
        reversed.add(
          WordAlignmentResult(
            status: WordAlignmentStatus.missing,
            expectedWord: expected[i - 1],
          ),
        );
        i -= 1;
      } else {
        reversed.add(
          WordAlignmentResult(
            status: WordAlignmentStatus.extra,
            heardWord: recognizedRaw[j - 1],
          ),
        );
        j -= 1;
      }
    }

    final wordResults = reversed.reversed.toList(growable: false);
    var correct = 0;
    var wrong = 0;
    var missing = 0;
    var extra = 0;
    for (final item in wordResults) {
      switch (item.status) {
        case WordAlignmentStatus.correct:
          correct += 1;
          break;
        case WordAlignmentStatus.wrong:
          wrong += 1;
          break;
        case WordAlignmentStatus.missing:
          missing += 1;
          break;
        case WordAlignmentStatus.extra:
          extra += 1;
          break;
      }
    }

    final accuracy = expected.isEmpty
        ? 0
        : (((correct - (extra * 0.25)) / expected.length) * 100)
            .round()
            .clamp(0, 100);

    final fluency = _computeFluency(
      wpm: wpm,
      pauseCount: pauseCount,
      fillerCount: fillerCount,
    );

    return SpeechAnswerEvaluation(
      expectedText: expectedText,
      recognizedText: recognizedText,
      normalizedExpectedWords: expected,
      normalizedRecognizedWords: recognizedRaw,
      wordResults: wordResults,
      accuracyPercentage: accuracy,
      fluencyScore: fluency,
      wordsPerMinute: wpm,
      pauseCount: pauseCount,
      fillerWordCount: fillerCount,
      correctCount: correct,
      wrongCount: wrong,
      missingCount: missing,
      extraCount: extra,
    );
  }

  static int _computeFluency({
    required double wpm,
    required int pauseCount,
    required int fillerCount,
  }) {
    if (wpm <= 0) return 0;
    final int wpmScore;
    if (wpm >= 105 && wpm <= 155) {
      wpmScore = 92;
    } else if (wpm >= 85 && wpm < 105) {
      wpmScore = (74 + ((wpm - 85) / 20) * 18).round();
    } else if (wpm > 155 && wpm <= 180) {
      wpmScore = (92 - ((wpm - 155) / 25) * 14).round();
    } else if (wpm < 85) {
      wpmScore = (42 + (wpm / 85) * 32).round();
    } else {
      wpmScore = math.max(52, (78 - ((wpm - 180) * 0.4)).round());
    }
    final pausePenalty = math.min(28, pauseCount * 5);
    final fillerPenalty = math.min(24, fillerCount * 4);
    return (wpmScore - pausePenalty - fillerPenalty).clamp(25, 100);
  }
}
