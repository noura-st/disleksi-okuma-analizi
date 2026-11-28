import re
from collections import Counter
from difflib import SequenceMatcher


FINAL_LABELS = {
    "harf_atlama",
    "harf_ekleme",
    "harf_degistirme",
    "harf_yer_degistirme",
    "kelime_degistirme",
    "belirsiz",
    "okuma_dogru",
}

LABEL_MAPPING = {
    "hece_atlama": "harf_atlama",
    "hece_ekleme": "harf_ekleme",
    "kelime_atlama": "belirsiz",
    "kelime_bolme": "belirsiz",
    "sert_yumusak_ses": "harf_degistirme",
}

SOFT_HARD_PAIRS = {
    ("p", "b"),
    ("b", "p"),
    ("t", "d"),
    ("d", "t"),
    ("k", "g"),
    ("g", "k"),
    ("ç", "c"),
    ("c", "ç"),
    ("s", "z"),
    ("z", "s"),
}


def normalize_text(text):
    text = (text or "").casefold()
    text = re.sub(r"[^\w\s]", " ", text, flags=re.UNICODE)
    text = re.sub(r"\s+", " ", text).strip()
    return text


def simplify_label(label):
    simplified = LABEL_MAPPING.get(label, label)
    return simplified if simplified in FINAL_LABELS else "belirsiz"


def levenshtein_ops(reference, prediction):
    rows = len(reference) + 1
    cols = len(prediction) + 1
    dp = [[0] * cols for _ in range(rows)]

    for i in range(rows):
        dp[i][0] = i
    for j in range(cols):
        dp[0][j] = j

    for i in range(1, rows):
        for j in range(1, cols):
            replace_cost = 0 if reference[i - 1] == prediction[j - 1] else 1
            dp[i][j] = min(
                dp[i - 1][j] + 1,
                dp[i][j - 1] + 1,
                dp[i - 1][j - 1] + replace_cost,
            )

    operations = []
    i = len(reference)
    j = len(prediction)

    while i > 0 or j > 0:
        if i > 0 and j > 0 and reference[i - 1] == prediction[j - 1]:
            i -= 1
            j -= 1
        elif i > 0 and j > 0 and dp[i][j] == dp[i - 1][j - 1] + 1:
            operations.append(("replace", reference[i - 1], prediction[j - 1]))
            i -= 1
            j -= 1
        elif i > 0 and dp[i][j] == dp[i - 1][j] + 1:
            operations.append(("delete", reference[i - 1], ""))
            i -= 1
        else:
            operations.append(("insert", "", prediction[j - 1]))
            j -= 1

    operations.reverse()
    return operations


def levenshtein_distance(reference, prediction):
    return len(levenshtein_ops(reference, prediction))


def has_adjacent_transposition(reference, prediction):
    if len(reference) != len(prediction):
        return False

    for index in range(len(reference) - 1):
        if reference[index] == reference[index + 1]:
            continue

        swapped = (
            reference[:index]
            + reference[index + 1]
            + reference[index]
            + reference[index + 2 :]
        )

        if swapped == prediction:
            return True

    return False


def word_error_labels(reference, prediction):
    if reference == prediction:
        return []

    if has_adjacent_transposition(reference, prediction):
        return ["harf_yer_degistirme"]

    if len(reference) >= 2 and len(prediction) >= 2:
        similarity = SequenceMatcher(None, reference, prediction).ratio()
        if similarity < 0.35:
            return ["kelime_degistirme"]

    operations = levenshtein_ops(reference, prediction)
    labels = []
    index = 0

    while index < len(operations):
        operation, source_char, target_char = operations[index]

        if operation == "delete":
            run_length = 1
            while (
                index + run_length < len(operations)
                and operations[index + run_length][0] == "delete"
            ):
                run_length += 1
            labels.append("hece_atlama" if run_length >= 2 else "harf_atlama")
            index += run_length
            continue

        if operation == "insert":
            run_length = 1
            while (
                index + run_length < len(operations)
                and operations[index + run_length][0] == "insert"
            ):
                run_length += 1
            labels.append("hece_ekleme" if run_length >= 2 else "harf_ekleme")
            index += run_length
            continue

        if operation == "replace":
            if (source_char, target_char) in SOFT_HARD_PAIRS:
                labels.append("sert_yumusak_ses")
            else:
                labels.append("harf_degistirme")

        index += 1

    return labels or ["belirsiz"]


def legacy_replacement_label(reference, prediction):
    if reference == prediction:
        return None

    if len(reference) == len(prediction):
        mismatch_indexes = [
            index
            for index, (reference_char, prediction_char) in enumerate(
                zip(reference, prediction)
            )
            if reference_char != prediction_char
        ]

        if len(mismatch_indexes) == 2:
            first, second = mismatch_indexes
            if (
                reference[first] == prediction[second]
                and reference[second] == prediction[first]
            ):
                return "harf_yer_degistirme"

    matcher = SequenceMatcher(None, reference, prediction)
    operations = [opcode for opcode in matcher.get_opcodes() if opcode[0] != "equal"]

    if not operations:
        return None

    operation_types = {opcode[0] for opcode in operations}

    if operation_types <= {"delete"}:
        return "harf_atlama"

    if operation_types <= {"insert"}:
        return "harf_ekleme"

    if operation_types <= {"replace"}:
        changed_pairs = []
        for _, i1, i2, j1, j2 in operations:
            ref_part = reference[i1:i2]
            pred_part = prediction[j1:j2]
            if len(ref_part) != len(pred_part):
                return "harf_atlama" if len(ref_part) > len(pred_part) else "harf_ekleme"
            changed_pairs.extend(zip(ref_part, pred_part))

        if changed_pairs and all(pair in SOFT_HARD_PAIRS for pair in changed_pairs):
            return "sert_yumusak_ses"

        return "harf_degistirme"

    if "delete" in operation_types and "insert" not in operation_types:
        return "harf_atlama"

    if "insert" in operation_types and "delete" not in operation_types:
        return "harf_ekleme"

    ratio = SequenceMatcher(None, reference, prediction).ratio()
    if ratio < 0.45:
        return "kelime_degistirme"

    return "harf_degistirme"


def legacy_detect_label(correct_text, stt_text):
    reference = normalize_text(correct_text)
    prediction = normalize_text(stt_text)

    if reference == prediction:
        return "okuma_dogru"

    reference_words = reference.split()
    prediction_words = prediction.split()

    if not reference_words or not prediction_words:
        return "kelime_atlama" if reference_words else "belirsiz"

    matcher = SequenceMatcher(None, reference_words, prediction_words)
    labels = []

    for tag, i1, i2, j1, j2 in matcher.get_opcodes():
        if tag == "equal":
            continue

        ref_block = reference_words[i1:i2]
        pred_block = prediction_words[j1:j2]

        if tag == "delete":
            labels.append("kelime_atlama")
            continue

        if tag == "insert":
            labels.append("kelime_bolme")
            continue

        if len(ref_block) == 1 and len(pred_block) > 1:
            labels.append("kelime_bolme" if "".join(pred_block) == ref_block[0] else "kelime_degistirme")
            continue

        if len(ref_block) > 1 and len(pred_block) == 1:
            labels.append("kelime_atlama")
            continue

        if len(ref_block) != len(pred_block):
            labels.append("kelime_degistirme")
            continue

        for reference_word, prediction_word in zip(ref_block, pred_block):
            label = legacy_replacement_label(reference_word, prediction_word)
            if label:
                labels.append(label)

    if not labels:
        return "belirsiz"

    priority = [
        "kelime_atlama",
        "kelime_bolme",
        "kelime_degistirme",
        "sert_yumusak_ses",
        "harf_yer_degistirme",
        "harf_atlama",
        "harf_ekleme",
        "harf_degistirme",
        "belirsiz",
    ]
    counts = Counter(labels)
    return min(counts, key=lambda label: (-counts[label], priority.index(label)))


def levenshtein_detect_label(correct_text, stt_text):
    reference = normalize_text(correct_text)
    prediction = normalize_text(stt_text)

    if reference == prediction:
        return "okuma_dogru"

    reference_words = reference.split()
    prediction_words = prediction.split()

    if not reference_words or not prediction_words:
        return "kelime_atlama" if reference_words else "belirsiz"

    matcher = SequenceMatcher(None, reference_words, prediction_words)
    labels = []

    for tag, i1, i2, j1, j2 in matcher.get_opcodes():
        if tag == "equal":
            continue

        ref_block = reference_words[i1:i2]
        pred_block = prediction_words[j1:j2]

        if tag == "delete":
            labels.append("kelime_atlama")
            continue

        if tag == "insert":
            labels.append("kelime_bolme")
            continue

        if len(ref_block) == 1 and len(pred_block) > 1:
            labels.append("kelime_bolme" if "".join(pred_block) == ref_block[0] else "kelime_degistirme")
            continue

        if len(ref_block) > 1 and len(pred_block) == 1:
            labels.append("kelime_atlama")
            continue

        if len(ref_block) != len(pred_block):
            labels.append("kelime_degistirme")
            continue

        for reference_word, prediction_word in zip(ref_block, pred_block):
            labels.extend(word_error_labels(reference_word, prediction_word))

    if not labels:
        return "belirsiz"

    priority = [
        "okuma_dogru",
        "harf_yer_degistirme",
        "sert_yumusak_ses",
        "hece_atlama",
        "hece_ekleme",
        "harf_atlama",
        "harf_ekleme",
        "harf_degistirme",
        "kelime_degistirme",
        "kelime_atlama",
        "kelime_bolme",
        "belirsiz",
    ]
    weights = {
        "harf_yer_degistirme": 3.0,
        "sert_yumusak_ses": 2.0,
        "hece_atlama": 1.8,
        "hece_ekleme": 1.8,
        "harf_degistirme": 1.2,
    }
    counts = Counter(labels)
    return min(
        counts,
        key=lambda label: (
            -(counts[label] * weights.get(label, 1.0)),
            priority.index(label),
        ),
    )


def detect_error_label(correct_text, stt_text):
    """Return the final simplified error label for a reference/STT text pair."""
    normalized_correct = normalize_text(correct_text)
    normalized_stt = normalize_text(stt_text)

    if (
        normalized_correct == normalized_stt
        and levenshtein_distance(normalized_correct, normalized_stt) == 0
    ):
        return "okuma_dogru"

    legacy_label = legacy_detect_label(correct_text, stt_text)
    levenshtein_label = levenshtein_detect_label(correct_text, stt_text)
    use_levenshtein_for = {
        "harf_degistirme",
        "kelime_bolme",
        "harf_ekleme",
        "kelime_atlama",
        "harf_atlama",
        "kelime_degistirme",
        "sert_yumusak_ses",
    }

    if legacy_label in use_levenshtein_for:
        return simplify_label(levenshtein_label)

    return simplify_label(legacy_label)
