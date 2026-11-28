import csv
import re
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
FINAL_PAIRS_PATH = PROJECT_ROOT / "data" / "final_pairs.csv"
SOURCE_PATH = Path(
    r"C:\Users\r1\.codex\attachments\5ec33c72-e5e8-46c5-a36e-ce2321fd68df\pasted-text.txt"
)

LABEL_TEXT = """
1 | harf_yer_degistirme
2 | harf_yer_degistirme
3 | sert_yumusak_ses
4 | harf_yer_degistirme
5 | harf_yer_degistirme
6 | harf_ekleme,sert_yumusak_ses
7 | harf_degistirme
8 | harf_yer_degistirme
9 | harf_yer_degistirme
10 | harf_degistirme,sert_yumusak_ses
11 | hece_ekleme
12 | sert_yumusak_ses,harf_yer_degistirme
13 | harf_yer_degistirme
14 | hece_atlama
15 | sert_yumusak_ses
16 | harf_yer_degistirme
17 | harf_yer_degistirme
18 | harf_yer_degistirme,sert_yumusak_ses
19 | harf_degistirme
20 | sert_yumusak_ses,harf_ekleme
21 | harf_atlama
22 | harf_yer_degistirme
23 | harf_atlama
24 | harf_yer_degistirme
25 | sert_yumusak_ses,harf_degistirme
26 | hece_atlama
27 | hece_ekleme
28 | harf_degistirme,kelime_degistirme
29 | sert_yumusak_ses
30 | harf_yer_degistirme
31 | hece_atlama
32 | harf_degistirme
33 | kelime_degistirme
34 | harf_yer_degistirme
35 | hece_ekleme
36 | hece_ekleme
37 | sert_yumusak_ses
38 | harf_degistirme
39 | sert_yumusak_ses,harf_yer_degistirme
40 | harf_degistirme
41 | hece_ekleme
42 | harf_degistirme
43 | sert_yumusak_ses
44 | hece_ekleme,harf_degistirme
45 | harf_degistirme,harf_ekleme
46 | harf_atlama
47 | harf_yer_degistirme
48 | harf_atlama,harf_degistirme
49 | sert_yumusak_ses
50 | hece_ekleme,harf_yer_degistirme
51 | harf_ekleme,harf_yer_degistirme
52 | harf_degistirme,harf_yer_degistirme
53 | harf_degistirme
54 | harf_yer_degistirme
55 | harf_atlama,harf_degistirme
56 | harf_atlama
57 | harf_yer_degistirme
58 | harf_atlama
59 | harf_degistirme
60 | harf_yer_degistirme
61 | sert_yumusak_ses
62 | harf_atlama,harf_degistirme
63 | hece_atlama
64 | sert_yumusak_ses
65 | harf_yer_degistirme
66 | harf_yer_degistirme
67 | harf_yer_degistirme
68 | sert_yumusak_ses,harf_degistirme
69 | harf_atlama
70 | harf_degistirme
71 | harf_yer_degistirme
72 | harf_degistirme
73 | sert_yumusak_ses
74 | harf_yer_degistirme
75 | sert_yumusak_ses
76 | harf_degistirme
77 | harf_atlama
78 | harf_atlama
79 | harf_atlama
80 | harf_degistirme
81 | sert_yumusak_ses
82 | harf_atlama
83 | harf_atlama,harf_degistirme
84 | harf_degistirme,harf_atlama
85 | harf_atlama
86 | sert_yumusak_ses
87 | harf_atlama
88 | harf_yer_degistirme
89 | hece_atlama
90 | harf_degistirme
91 | okuma_dogru
92 | harf_atlama
93 | hece_ekleme
94 | okuma_dogru
95 | okuma_dogru
96 | okuma_dogru
97 | okuma_dogru
98 | harf_atlama
99 | okuma_dogru
100 | sert_yumusak_ses
101 | harf_atlama
102 | harf_degistirme
103 | sert_yumusak_ses
104 | harf_ekleme
105 | hece_atlama
106 | harf_ekleme,harf_degistirme
107 | harf_degistirme
108 | sert_yumusak_ses
109 | harf_atlama
110 | harf_degistirme
111 | harf_atlama
112 | harf_atlama
113 | harf_atlama
"""


def parse_labels():
    labels = dict(re.findall(r"^\s*(\d+)\s*\|\s*([^\n]+?)\s*$", LABEL_TEXT, flags=re.MULTILINE))
    if len(labels) != 113:
        raise RuntimeError(f"113 label bekleniyordu, {len(labels)} bulundu.")
    return labels


def parse_error_texts():
    text = SOURCE_PATH.read_text(encoding="utf-8")
    marker = "yanlıs cumlelerde bunlar"
    wrong_section = text.split(marker, 1)[1]
    wrong_section = wrong_section.split("bu verdıgım duzeltmeler", 1)[0]

    original = {
        order: value.strip()
        for order, value in re.findall(r'^\s*(\d{1,3})\s+"([^"]*)"', wrong_section, flags=re.MULTILINE)
    }
    if len(original) != 113:
        raise RuntimeError(f"113 yanlış cümle bekleniyordu, {len(original)} bulundu.")

    fixed = {}
    for order in range(1, 61):
        fixed[str(order)] = original[str(order)]
    for order in range(61, 70):
        fixed[str(order)] = original[str(order + 1)]
    fixed["70"] = "Kipabçıdan yeni roman aldım."
    for order in range(71, 114):
        fixed[str(order)] = original[str(order)]

    if len(fixed) != 113:
        raise RuntimeError(f"113 düzeltilmiş cümle bekleniyordu, {len(fixed)} bulundu.")
    return fixed


def main():
    error_labels = parse_labels()
    error_texts = parse_error_texts()

    with FINAL_PAIRS_PATH.open("r", encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        fieldnames = list(reader.fieldnames or [])
        rows = list(reader)

    for column in ("error_text", "error_labels"):
        if column not in fieldnames:
            fieldnames.append(column)

    total_r3 = 0
    updated = 0
    missing = []

    for row in rows:
        if row.get("recorder", "").strip() != "n":
            continue

        total_r3 += 1
        order = row.get("order", "").strip()
        if order not in error_texts or order not in error_labels:
            row["error_text"] = ""
            row["error_labels"] = ""
            missing.append(order)
            continue

        row["error_text"] = error_texts[order]
        row["error_labels"] = error_labels[order]
        updated += 1

    with FINAL_PAIRS_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    print(f"Toplam recorder=n satiri: {total_r3}")
    print(f"Guncellenen satir sayisi: {updated}")
    print(f"Bos kalan satir sayisi: {total_r3 - updated}")
    print(f"Eksik eslesme sayisi: {len(missing)}")
    if missing:
        print("Eksik order degerleri:")
        for order in sorted(set(missing), key=lambda value: int(value) if value.isdigit() else value):
            print(order)


if __name__ == "__main__":
    main()
