import csv
from pathlib import Path


PROJECT_ROOT = Path(__file__).resolve().parents[1]
FINAL_PAIRS_PATH = PROJECT_ROOT / "data" / "final_pairs.csv"

ERROR_TEXTS = {
    "1": "Kipatları çantama koydum.",
    "2": "Kameli masanın üstüne bıraktım.",
    "3": "Tefterimi çantadan çıkardım.",
    "4": "Bahçede çocuklar oyon oynuyordu.",
    "5": "Kardeşim kamelini kaybetti.",
    "6": "Öğretmen sınıfa girince konuşmayı bıratkı.",
    "7": "Masadaki kipabı alıp çantama koydum.",
    "8": "Sabah erken kalkıp hazrılanmak zorundaydım.",
    "9": "Dadam bana pazardan dal aldı.",
    "10": "Öğretmen tahtaya yeni kemler yazdı.",
    "11": "Dün akşam alemle birlikte yemek yedik.",
    "12": "Öğenciler sınıfta öğetmeni dinledi.",
    "13": "Kırmızı kameli çantama koydum.",
    "14": "Kipatçıdan yeni romam aldım.",
    "15": "Sabah erkeden oluka gitmek zorunda kaldım.",
    "16": "Bugün öğretmen yeni bir konu analtı.",
    "17": "Arkadaşım bana yadım etmek istedi.",
    "18": "Sabah kahvaltıda yumurta ve peynil yedim.",
    "19": "Bahçedeki çilkeri setepe koydum.",
    "20": "Annem dolaptan temiz tadak çıkardı.",
    "21": "Çocuk medrivenden dikatlice indi.",
    "22": "Öğretmen resimdek ayrıntaları anlattı.",
    "23": "Yağmur başlayınca şemşiyemi açtım.",
    "24": "Çantamdaki nakası nasaya bıraktım.",
    "25": "Sınıfta herkes sıyırla cevap verdi.",
    "26": "Elindeki darbağı dikkatlice masaya koydu.",
    "27": "Çocuk bahçede kırmızt uçurma uçurdu.",
    "28": "Annem pazardan tomades ve narul aldı.",
    "29": "Kuzenim tabeltte yeni bir oyun açtı.",
    "30": "Şoför duğara yaklaşınca yavaşladı.",
    "31": "Öğrenci soruyu tahtada çömeye çalıştı.",
    "32": "Annem berdeyi açıp odayı havalandırdı.",
    "33": "Kardeşim aynadaki çigziyi fark etti.",
    "34": "Sabah marketten yoğrut ve zeynit aldım.",
    "35": "Arkdaşım la birlikte sinemaya gittim.",
    "36": "Kardeşim oyuncak arbayı tamir etti.",
    "37": "Babam mutfaktaki nusluğu tamir etti.",
    "38": "Yemekten sonra sorfayı birlikte topladık.",
    "39": "Sabah sevrisi kaçırmamak için koştu.",
    "40": "Kütüphanede sessiz bir küede oturdum.",
    "41": "Bencereden dışarı baktım.",
    "42": "Bahçedeki kediler nana yedi.",
    "43": "Davuk yemeği çok güzeldi.",
    "44": "Dün akşam bir arkadaşıp geldi.",
    "45": "Kalapalık bir ortamda konuşmak zor oldu.",
    "46": "Dün gece geç saatlere kadar ders çaltım.",
    "47": "Proje sumunumu yarın yapacağız.",
    "48": "Gurup çalışması dize çok şey kattı.",
    "49": "Proramı dikkatlice incelememiz gerekiyor.",
    "50": "Pılan yaptım ve hemen uyulamaya başladım.",
}

ERROR_LABELS = {
    "1": "harf_yer_degistirme",
    "2": "harf_yer_degistirme",
    "3": "sert_yumusak_ses",
    "4": "harf_degistirme",
    "5": "harf_yer_degistirme",
    "6": "harf_yer_degistirme",
    "7": "harf_degistirme",
    "8": "harf_atlama,harf_yer_degistirme",
    "9": "sert_yumusak_ses",
    "10": "hece_atlama",
    "11": "harf_atlama",
    "12": "harf_atlama",
    "13": "harf_yer_degistirme",
    "14": "harf_degistirme",
    "15": "harf_atlama,harf_yer_degistirme,kelime_degistirme",
    "16": "harf_yer_degistirme",
    "17": "harf_atlama",
    "18": "harf_degistirme",
    "19": "harf_yer_degistirme",
    "20": "harf_degistirme",
    "21": "harf_yer_degistirme,harf_atlama",
    "22": "harf_atlama,harf_degistirme",
    "23": "harf_degistirme",
    "24": "harf_degistirme",
    "25": "hece_ekleme",
    "26": "harf_yer_degistirme",
    "27": "harf_degistirme,harf_atlama",
    "28": "harf_yer_degistirme,harf_degistirme",
    "29": "harf_yer_degistirme",
    "30": "harf_yer_degistirme",
    "31": "harf_atlama",
    "32": "sert_yumusak_ses",
    "33": "harf_yer_degistirme",
    "34": "hece_ekleme,harf_yer_degistirme",
    "35": "harf_atlama,kelime_bolme",
    "36": "harf_atlama",
    "37": "harf_degistirme",
    "38": "harf_yer_degistirme",
    "39": "harf_yer_degistirme",
    "40": "harf_atlama,harf_degistirme",
    "41": "sert_yumusak_ses",
    "42": "harf_degistirme",
    "43": "sert_yumusak_ses",
    "44": "harf_degistirme",
    "45": "sert_yumusak_ses",
    "46": "harf_atlama,harf_degistirme",
    "47": "harf_yer_degistirme",
    "48": "hece_ekleme,harf_degistirme",
    "49": "harf_atlama",
    "50": "hece_ekleme,harf_atlama",
}


def main():
    with FINAL_PAIRS_PATH.open("r", encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        original_fieldnames = reader.fieldnames or []
        rows = list(reader)

    fieldnames = [name for name in original_fieldnames if name not in {"error_text", "error_labels"}]
    fieldnames.extend(["error_text", "error_labels"])

    updated = 0
    for row in rows:
        if row.get("recorder", "").strip().lower() != "b":
            row["error_text"] = ""
            row["error_labels"] = ""
            continue

        order = row.get("order", "").strip()
        row["error_text"] = ERROR_TEXTS.get(order, "")
        row["error_labels"] = ERROR_LABELS.get(order, "")
        if row["error_text"] and row["error_labels"]:
            updated += 1

    with FINAL_PAIRS_PATH.open("w", encoding="utf-8", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    print(f"Toplam satir: {len(rows)}")
    print(f"Guncellenen r1 satiri: {updated}")
    print(f"Diger recorder satirlari bos birakildi: {len(rows) - updated}")


if __name__ == "__main__":
    main()
