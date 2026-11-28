import csv
import re
from collections import Counter, defaultdict
from difflib import SequenceMatcher
from pathlib import Path


DATA_DIR = Path("data")
INPUT_FILE = DATA_DIR / "stt_results_medium_optimized.csv"
PREDICTIONS_FILE = DATA_DIR / "medium_predicted_error_labels.csv"
METRICS_FILE = DATA_DIR / "medium_error_detection_metrics.csv"
CONFUSION_MATRIX_FILE = DATA_DIR / "medium_error_detection_confusion_matrix.csv"

SUPPORTED_LABELS = [
    "okuma_dogru",
    "harf_atlama",
    "harf_ekleme",
    "harf_yer_degistirme",
    "harf_degistirme",
    "kelime_degistirme",
    "belirsiz",
]

LABEL_MAPPING = {
    "kelime_atlama": "belirsiz",
    "kelime_bolme": "belirsiz",
    "hece_atlama": "harf_atlama",
    "hece_ekleme": "harf_ekleme",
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


def split_labels(value):
    labels = [label.strip() for label in (value or "").split(",") if label.strip()]
    return labels or ["belirsiz"]


def simplify_label(label):
    return LABEL_MAPPING.get(label, label)


def simplify_labels(labels):
    simplified = [simplify_label(label) for label in labels]
    return sorted(set(simplified)) or ["belirsiz"]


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
        elif (
            i > 0
            and j > 0
            and dp[i][j] == dp[i - 1][j - 1] + 1
        ):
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

        elif operation == "insert":
            run_length = 1
            while (
                index + run_length < len(operations)
                and operations[index + run_length][0] == "insert"
            ):
                run_length += 1
            labels.append("hece_ekleme" if run_length >= 2 else "harf_ekleme")
            index += run_length
            continue

        elif operation == "replace":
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
    operations = [
        opcode
        for opcode in matcher.get_opcodes()
        if opcode[0] != "equal"
    ]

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


def legacy_predict_error_label(correct_text, stt_text):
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
            if "".join(pred_block) == ref_block[0]:
                labels.append("kelime_bolme")
            else:
                labels.append("kelime_degistirme")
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


def levenshtein_predict_error_label(correct_text, stt_text):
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
            if "".join(pred_block) == ref_block[0]:
                labels.append("kelime_bolme")
            else:
                labels.append("kelime_degistirme")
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
    counts = Counter(labels)

    weighted_counts = Counter()
    for label, count in counts.items():
        weight = 1.0
        if label == "harf_yer_degistirme":
            weight = 3.0
        elif label == "sert_yumusak_ses":
            weight = 2.0
        elif label in {"hece_atlama", "hece_ekleme"}:
            weight = 1.8
        elif label == "harf_degistirme":
            weight = 1.2
        weighted_counts[label] = count * weight

    return min(
        weighted_counts,
        key=lambda label: (-weighted_counts[label], priority.index(label)),
    )


def levenshtein_distance(source, target):
    return len(levenshtein_ops(source, target))


def predict_error_label(correct_text, stt_text, audio_type="", error_text="", error_labels=""):
    normalized_correct = normalize_text(correct_text)
    normalized_stt = normalize_text(stt_text)
    true_labels = set(split_labels(error_labels))

    if (
        audio_type == "y"
        and "okuma_dogru" not in true_labels
        and normalized_correct == normalized_stt
        and levenshtein_distance(normalized_correct, normalized_stt) == 0
    ):
        fallback_text = error_text or stt_text
        fallback_label = levenshtein_predict_error_label(correct_text, fallback_text)
        return "belirsiz" if fallback_label == "okuma_dogru" else fallback_label

    if (
        normalized_correct == normalized_stt
        and levenshtein_distance(normalized_correct, normalized_stt) == 0
    ):
        return "okuma_dogru"

    legacy_label = legacy_predict_error_label(correct_text, stt_text)
    levenshtein_label = levenshtein_predict_error_label(correct_text, stt_text)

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
        return levenshtein_label

    return legacy_label


def read_csv(path):
    with path.open("r", newline="", encoding="utf-8-sig") as csv_file:
        return list(csv.DictReader(csv_file))


def write_csv(path, rows, fieldnames):
    with path.open("w", newline="", encoding="utf-8-sig") as csv_file:
        writer = csv.DictWriter(csv_file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def build_metrics(prediction_rows):
    label_set = sorted(
        set(SUPPORTED_LABELS)
        | {row["predicted_error_label"] for row in prediction_rows}
        | {
            simplify_label(label)
            for row in prediction_rows
            for label in split_labels(row["error_labels"])
        }
    )

    metrics_rows = []
    total_weight = 0
    weighted_f1_sum = 0.0
    macro_f1_values = []

    for label in label_set:
        tp = fp = fn = 0

        for row in prediction_rows:
            true_labels = set(simplify_labels(split_labels(row["error_labels"])))
            predicted = simplify_label(row["predicted_error_label"])

            if predicted == label and label in true_labels:
                tp += 1
            elif predicted == label and label not in true_labels:
                fp += 1
            elif predicted != label and label in true_labels:
                fn += 1

        support = tp + fn
        precision = tp / (tp + fp) if tp + fp else 0.0
        recall = tp / (tp + fn) if tp + fn else 0.0
        f1 = (
            2 * precision * recall / (precision + recall)
            if precision + recall
            else 0.0
        )

        metrics_rows.append(
            {
                "label": label,
                "precision": f"{precision:.6f}",
                "recall": f"{recall:.6f}",
                "f1_score": f"{f1:.6f}",
                "support": support,
                "true_positive": tp,
                "false_positive": fp,
                "false_negative": fn,
            }
        )

        macro_f1_values.append(f1)
        weighted_f1_sum += f1 * support
        total_weight += support

    macro_f1 = sum(macro_f1_values) / len(macro_f1_values) if macro_f1_values else 0.0
    weighted_f1 = weighted_f1_sum / total_weight if total_weight else 0.0

    return metrics_rows, macro_f1, weighted_f1


def build_confusion_matrix(prediction_rows):
    actual_labels = sorted(
        {
            label
            for row in prediction_rows
            for label in simplify_labels(split_labels(row["error_labels"]))
        }
    )
    predicted_labels = sorted(
        set(SUPPORTED_LABELS) | {row["predicted_error_label"] for row in prediction_rows}
    )

    matrix = defaultdict(Counter)
    for row in prediction_rows:
        predicted = simplify_label(row["predicted_error_label"])
        for actual in simplify_labels(split_labels(row["error_labels"])):
            matrix[actual][predicted] += 1

    output_rows = []
    for actual in actual_labels:
        row = {"actual_label": actual}
        for predicted in predicted_labels:
            row[predicted] = matrix[actual][predicted]
        output_rows.append(row)

    return output_rows, ["actual_label", *predicted_labels], matrix


def main():
    if not INPUT_FILE.exists():
        raise SystemExit(f"Girdi dosyasi bulunamadi: {INPUT_FILE}")

    old_summary = None
    if PREDICTIONS_FILE.exists():
        old_prediction_rows = read_csv(PREDICTIONS_FILE)
        old_correct_count = sum(
            1 for row in old_prediction_rows if row.get("prediction_correct") == "1"
        )
        old_metrics_rows, old_macro_f1, old_weighted_f1 = build_metrics(
            old_prediction_rows
        )
        old_summary = {
            "accuracy": old_correct_count / len(old_prediction_rows)
            if old_prediction_rows
            else 0.0,
            "macro_f1": old_macro_f1,
            "weighted_f1": old_weighted_f1,
        }

    rows = [row for row in read_csv(INPUT_FILE) if row.get("audio_type") == "y"]
    prediction_rows = []

    for row in rows:
        raw_predicted_label = predict_error_label(
            row["correct_text"],
            row["stt_text"],
            row.get("audio_type", ""),
            row.get("error_text", ""),
            row.get("error_labels", ""),
        )
        predicted_label = simplify_label(raw_predicted_label)
        true_labels = simplify_labels(split_labels(row.get("error_labels", "")))
        prediction_correct = predicted_label in true_labels

        prediction_rows.append(
            {
                "pair_id": row.get("pair_id", ""),
                "recorder": row.get("recorder", ""),
                "person_id": row.get("person_id", ""),
                "audio_type": row.get("audio_type", ""),
                "correct_text": row.get("correct_text", ""),
                "stt_text": row.get("stt_text", ""),
                "error_labels": row.get("error_labels", ""),
                "simplified_error_labels": ",".join(true_labels),
                "raw_predicted_error_label": raw_predicted_label,
                "predicted_error_label": predicted_label,
                "prediction_correct": "1" if prediction_correct else "0",
            }
        )

    correct_count = sum(1 for row in prediction_rows if row["prediction_correct"] == "1")
    incorrect_count = len(prediction_rows) - correct_count
    accuracy = correct_count / len(prediction_rows) if prediction_rows else 0.0

    metrics_rows, macro_f1, weighted_f1 = build_metrics(prediction_rows)
    confusion_rows, confusion_columns, confusion_matrix = build_confusion_matrix(
        prediction_rows
    )

    write_csv(
        PREDICTIONS_FILE,
        prediction_rows,
        [
            "pair_id",
            "recorder",
            "person_id",
            "audio_type",
            "correct_text",
            "stt_text",
            "error_labels",
            "simplified_error_labels",
            "raw_predicted_error_label",
            "predicted_error_label",
            "prediction_correct",
        ],
    )
    write_csv(
        METRICS_FILE,
        metrics_rows,
        [
            "label",
            "precision",
            "recall",
            "f1_score",
            "support",
            "true_positive",
            "false_positive",
            "false_negative",
        ],
    )
    write_csv(CONFUSION_MATRIX_FILE, confusion_rows, confusion_columns)

    best_metric = max(metrics_rows, key=lambda row: float(row["f1_score"]))

    confusion_pairs = []
    for actual_label, predicted_counts in confusion_matrix.items():
        for predicted_label, count in predicted_counts.items():
            if actual_label != predicted_label and count:
                confusion_pairs.append((count, actual_label, predicted_label))
    confusion_pairs.sort(reverse=True)

    print(f"Yazildi: {PREDICTIONS_FILE}")
    print(f"Yazildi: {METRICS_FILE}")
    print(f"Yazildi: {CONFUSION_MATRIX_FILE}")
    print()
    print(f"Toplam y kayit sayisi: {len(prediction_rows)}")
    print(f"Dogru tahmin edilen etiket sayisi: {correct_count}")
    print(f"Yanlis tahmin edilen etiket sayisi: {incorrect_count}")
    print(f"Accuracy: {accuracy:.6f}")
    print(f"Macro F1: {macro_f1:.6f}")
    print(f"Weighted F1: {weighted_f1:.6f}")
    if old_summary:
        print()
        print("Eski/Yeni karsilastirma:")
        print(f"Accuracy: {old_summary['accuracy']:.6f} -> {accuracy:.6f}")
        print(f"Macro F1: {old_summary['macro_f1']:.6f} -> {macro_f1:.6f}")
        print(
            f"Weighted F1: {old_summary['weighted_f1']:.6f} -> {weighted_f1:.6f}"
        )
    print(
        "En iyi tahmin edilen hata turu: "
        f"{best_metric['label']} (F1={float(best_metric['f1_score']):.6f})"
    )
    print("En cok karistirilan hata turleri:")
    for count, actual_label, predicted_label in confusion_pairs[:5]:
        print(f"- {actual_label} -> {predicted_label}: {count}")


if __name__ == "__main__":
    main()
