"""Exercise recommendations for final error-label classes."""

FINAL_LABELS = {
    "harf_atlama",
    "harf_ekleme",
    "harf_degistirme",
    "harf_yer_degistirme",
    "kelime_degistirme",
    "belirsiz",
    "okuma_dogru",
}


EXERCISES = {
    "harf_atlama": {
        "exercise_title": "Eksik Harfi Bulma",
        "explanation": "Okuma sırasında atlanan harfleri fark etmeye ve kelimeyi tam okumaya odaklanır.",
        "instruction": "Kelimeyi yavaşça oku, her harfi parmağınla takip et ve eksik okunan harfi tekrar söyle.",
        "example": "kitap -> kitap; 'ktap' gibi eksik okunduysa 'i' harfine dikkat et.",
    },
    "harf_ekleme": {
        "exercise_title": "Fazla Harfi Ayıklama",
        "explanation": "Kelimeye eklenen gereksiz sesleri ayırt etmeyi güçlendirir.",
        "instruction": "Kelimeyi hecelerine ayır, sonra yazılı halindeki harflerle okuduğun harfleri karşılaştır.",
        "example": "kalem -> kalem; 'kalemem' gibi okunduysa fazla eklenen sesi çıkar.",
    },
    "harf_degistirme": {
        "exercise_title": "Doğru Harfi Seçme",
        "explanation": "Benzer sesli harflerin karıştırılmasını azaltmaya yardımcı olur.",
        "instruction": "Karıştırılan harfi işaretle, doğru harfi yüksek sesle tekrar et ve kelimeyi yeniden oku.",
        "example": "defter -> defter; 'tefter' okunduysa d/t seslerini karşılaştır.",
    },
    "harf_yer_degistirme": {
        "exercise_title": "Harf Sırası Çalışması",
        "explanation": "Kelime içindeki harf sırasını doğru takip etmeyi destekler.",
        "instruction": "Kelimedeki harfleri sırayla oku, sonra iki komşu harfin yer değiştirip değiştirmediğini kontrol et.",
        "example": "kalem -> kalem; 'kamle' okunduysa l ve e sırasını yeniden takip et.",
    },
    "kelime_degistirme": {
        "exercise_title": "Kelime Anlamı ve Görsel Eşleştirme",
        "explanation": "Okunan kelimenin yazılı kelimeyle aynı olup olmadığını anlam üzerinden kontrol ettirir.",
        "instruction": "Cümledeki hedef kelimeyi bul, anlamını söyle ve yazılı kelimeyle aynı kelimeyi okuduğundan emin ol.",
        "example": "pazardan domates aldım; 'patates' okunduysa domates kelimesine tekrar odaklan.",
    },
    "belirsiz": {
        "exercise_title": "Yavaş Okuma ve Tekrar Kontrol",
        "explanation": "Hata türü net olmadığında genel okuma doğruluğunu artırmaya yöneliktir.",
        "instruction": "Cümleyi önce yavaş oku, sonra kelime kelime tekrar et ve takıldığın yeri işaretle.",
        "example": "Bugün okula erken gittim. Cümleyi kelime kelime okuyup her kelimeyi yazıyla karşılaştır.",
    },
    "okuma_dogru": {
        "exercise_title": "Akıcılığı Koruma",
        "explanation": "Doğru okuma davranışını pekiştirir ve akıcılığı sürdürmeyi hedefler.",
        "instruction": "Cümleyi doğal hızda tekrar oku, vurgu ve tonlamayı korumaya çalış.",
        "example": "Bahçede çocuklar oyun oynuyordu. Cümleyi akıcı ve anlaşılır şekilde tekrar oku.",
    },
}


def recommend_exercise(predicted_error_label):
    """Return an exercise recommendation for a final predicted error label."""
    label = str(predicted_error_label).strip()
    if label not in FINAL_LABELS:
        label = "belirsiz"

    exercise = EXERCISES[label]
    return {
        "error_label": label,
        "exercise_title": exercise["exercise_title"],
        "explanation": exercise["explanation"],
        "instruction": exercise["instruction"],
        "example": exercise["example"],
    }
