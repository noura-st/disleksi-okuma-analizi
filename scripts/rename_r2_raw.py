import csv
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
r2_RAW_DIR = PROJECT_ROOT / "audio_raw" / "r2"
MAPPING_PATH = PROJECT_ROOT / "data" / "r2_mapping.csv"
SUPPORTED_EXTENSIONS = {".mp3", ".m4a", ".ogg"}


def read_mapping():
    if not MAPPING_PATH.exists():
        raise FileNotFoundError(f"Mapping dosyasi bulunamadi: {MAPPING_PATH}")

    with MAPPING_PATH.open("r", encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        required = {"person_id", "kayit_no", "sentence_id"}
        missing = required - set(reader.fieldnames or [])
        if missing:
            missing_text = ", ".join(sorted(missing))
            raise ValueError(f"Mapping dosyasinda eksik kolon(lar): {missing_text}")
        return list(reader)


def find_audio_files(stem):
    return sorted(
        path for path in r2_RAW_DIR.rglob("*")
        if path.is_file()
        and path.suffix.lower() in SUPPORTED_EXTENSIONS
        and path.stem == stem
    )


def build_rename_plan(rows):
    missing_files = []
    plan = []

    for row in rows:
        person_id = row["person_id"].strip()
        kayit_no = row["kayit_no"].strip()
        sentence_id = row["sentence_id"].strip()

        for reading_type in ("d", "y"):
            old_stem = f"nt_{person_id}_{kayit_no}_{reading_type}"
            new_stem = f"nt_{person_id}_{sentence_id}_{reading_type}"
            matches = find_audio_files(old_stem)

            if not matches:
                missing_files.append(f"{old_stem}.mp3/.m4a/.ogg")
                continue

            for source in matches:
                target = source.with_name(f"{new_stem}{source.suffix}")
                if source == target:
                    continue
                plan.append((source, target))

    return plan, missing_files


def validate_plan(plan):
    target_counts = {}
    for _, target in plan:
        target_counts[target] = target_counts.get(target, 0) + 1

    duplicate_targets = [path for path, count in target_counts.items() if count > 1]
    if duplicate_targets:
        names = "\n".join(str(path.relative_to(PROJECT_ROOT)) for path in sorted(duplicate_targets))
        raise ValueError(f"Ayni hedef dosyaya birden fazla rename var:\n{names}")

    planned_sources = {source for source, _ in plan}
    conflicts = [
        target
        for _, target in plan
        if target.exists() and target not in planned_sources
    ]
    if conflicts:
        names = "\n".join(str(path.relative_to(PROJECT_ROOT)) for path in sorted(conflicts))
        raise FileExistsError(f"Hedefte zaten var olan dosyalar var, uzerine yazilmadi:\n{names}")


def rename_with_temp_files(plan):
    temp_plan = []

    for index, (source, target) in enumerate(plan, start=1):
        temp = source.with_name(f"__tmp_r2_raw_rename_{index}__{source.name}")
        source.rename(temp)
        temp_plan.append((temp, target))

    renamed_count = 0
    for temp, target in temp_plan:
        temp.rename(target)
        renamed_count += 1

    return renamed_count


def main():
    if not r2_RAW_DIR.exists():
        raise FileNotFoundError(f"r2 raw klasoru bulunamadi: {r2_RAW_DIR}")

    rows = read_mapping()
    plan, missing_files = build_rename_plan(rows)
    validate_plan(plan)
    renamed_count = rename_with_temp_files(plan)

    print(f"{renamed_count} dosya degistirildi.")
    if missing_files:
        print("Eksik dosyalar:")
        for name in sorted(missing_files):
            print(name)


if __name__ == "__main__":
    main()
