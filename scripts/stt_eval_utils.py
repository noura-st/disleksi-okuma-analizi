import re
import string


TURKISH_TRANSLATION = str.maketrans({
    "I": "ı",
    "İ": "i",
})

PUNCTUATION_RE = re.compile(f"[{re.escape(string.punctuation)}“”‘’…—–·]")
SPACE_RE = re.compile(r"\s+")


def normalize_text(text):
    text = (text or "").translate(TURKISH_TRANSLATION).lower()
    text = PUNCTUATION_RE.sub(" ", text)
    return SPACE_RE.sub(" ", text).strip()


def levenshtein(left, right):
    if left == right:
        return 0
    if len(left) < len(right):
        left, right = right, left

    previous = list(range(len(right) + 1))
    for i, left_item in enumerate(left, 1):
        current = [i]
        for j, right_item in enumerate(right, 1):
            insert_cost = current[j - 1] + 1
            delete_cost = previous[j] + 1
            replace_cost = previous[j - 1] + (left_item != right_item)
            current.append(min(insert_cost, delete_cost, replace_cost))
        previous = current
    return previous[-1]


def evaluate_rows(rows):
    word_errors = 0
    word_total = 0
    char_errors = 0
    char_total = 0
    exact_count = 0

    for row in rows:
        expected = normalize_text(row.get("expected_text", ""))
        predicted = normalize_text(row.get("stt_text", ""))

        expected_words = expected.split()
        predicted_words = predicted.split()
        word_errors += levenshtein(expected_words, predicted_words)
        word_total += len(expected_words)

        char_errors += levenshtein(expected, predicted)
        char_total += len(expected)

        if expected == predicted:
            exact_count += 1

    total = len(rows)
    return {
        "rows": total,
        "wer": word_errors / word_total if word_total else 0.0,
        "cer": char_errors / char_total if char_total else 0.0,
        "exact_match_count": exact_count,
        "exact_match_percent": (exact_count / total * 100) if total else 0.0,
    }
