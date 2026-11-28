# Backend Deployment Rehberi

Bu rehber mobil uygulamanin sadece yerel IP ile calismamasini ve canli API adresine hazir olmasini saglar.

## Mevcut Backend Komutu

Yerel test icin backend su komutla calisir:

```powershell
py -m uvicorn scripts.end_to_end_demo:app --host 0.0.0.0 --port 8000
```

Mobil uygulamada Ayarlar > Backend Ortami alanindan iki adres tutulur:

- Local API adresi: `http://BILGISAYAR_IP:8000`
- Production API adresi: `https://disleksi-api.onrender.com` gibi deploy sonrasi verilen HTTPS adresi

Ortam `Production` secildiginde uygulama production adresini kullanir. API adresi ayarlardan degistirilebilir kalir.

## Local ve Production Farki

Local IP sistemi sadece demo ve gelistirme icindir. Telefonun PC ile ayni Wi-Fi'da olma sarti database icin degildir; backend su anda bilgisayarda calistigi icin telefon o bilgisayara yerel agdan ulasmak zorundadir.

Backend Render, Railway veya HuggingFace Spaces gibi internete acik bir ortama deploy edildiginde mobil uygulama ayni Wi-Fi istemeden Production API URL'ye baglanir. Bu durumda mobil uygulamada Ayarlar > Backend Ortami bolumunden `Production` secilmeli ve production HTTPS adresi yazilmalidir.

Mobil uygulama okunacak cumleleri artik kendi asset dosyasindan okur:

```text
mobile_app/assets/data/reading_sentences.json
```

Bu nedenle mobil uygulama `/random-sentence` endpoint'ine bagimli degildir. Backend sadece ses analizi icin kullanilir:

- Whisper/STT
- hata etiketi tahmini
- egzersiz onerisi

## Render

Projede Render icin su dosyalar hazirdir:

- `requirements.txt`
- `.python-version`
- `runtime.txt`
- `render.yaml`

Render web servisleri HTTP icin `0.0.0.0` host'una ve `PORT` environment variable degerine bind edilmelidir. Bu nedenle start command su sekilde kalmalidir:

```bash
uvicorn scripts.end_to_end_demo:app --host 0.0.0.0 --port $PORT
```

### Elle Web Service Olusturma

1. Projeyi GitHub reposuna yukle.
2. Render uzerinde New > Web Service sec.
3. Repo olarak bu projeyi sec.
4. Runtime olarak Python sec.
5. Python version icin `3.11.9` kullan. Render `.python-version` veya `PYTHON_VERSION` ayarini okuyabilir.
6. Build command:

```bash
pip install -r requirements.txt
```

7. Start command:

```bash
uvicorn scripts.end_to_end_demo:app --host 0.0.0.0 --port $PORT
```

8. Instance secimi: Whisper `medium` modeli bellek kullanir. Free/Starter instance yetersiz kalirsa daha yuksek RAM'li instance sec veya backend kodunda modeli gecici olarak `small` yap.
9. Deploy bittikten sonra verilen URL'yi mobil uygulamada Production API adresine yaz:

```text
https://PROJE_ADI.onrender.com
```

10. Test:

```text
https://PROJE_ADI.onrender.com/health
```

Ses analizi icin mobil uygulama su endpoint'e dosya gonderir:

```text
https://PROJE_ADI.onrender.com/analyze-reading
```

### Blueprint ile Olusturma

Render Dashboard'da New > Blueprint secip GitHub reposunu baglarsan `render.yaml` dosyasi build ve start command alanlarini otomatik doldurur.

## Railway

1. Railway uzerinde New Project > Deploy from GitHub repo sec.
2. Repo olarak bu projeyi sec.
3. Python ortaminda requirements kurulmasini sagla.
4. Start command:

```bash
uvicorn scripts.end_to_end_demo:app --host 0.0.0.0 --port $PORT
```

5. Railway domain olustur.
6. Mobil uygulamada Production API adresine Railway domainini yaz.

## HuggingFace Spaces

1. New Space olustur.
2. SDK olarak Docker secmek en guvenli yoldur.
3. Basit Dockerfile ornegi:

```dockerfile
FROM python:3.11-slim
WORKDIR /app
COPY . .
RUN pip install --no-cache-dir -r requirements.txt
EXPOSE 7860
CMD ["uvicorn", "scripts.end_to_end_demo:app", "--host", "0.0.0.0", "--port", "7860"]
```

4. Space URL'sini mobil uygulamada Production API adresi olarak kullan:

```text
https://KULLANICI-SPACE_ADI.hf.space
```

## Kontrol Listesi

- `/health` endpoint'i production URL'de 200 donmeli.
- `/analyze-reading` dosya yukleme ile calismali.
- Mobil uygulamada Ayarlar > Backend Ortami > Production secilmeli.
- Production API adresi HTTPS ile baslamali.
- Okunacak cumleler backend kapali olsa bile mobil asset dosyasindan gelmeli.
