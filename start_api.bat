@echo off
cd /d "C:\Users\r1\Desktop\Projelerim\disleksi_proje"
set PYTHONDONTWRITEBYTECODE=1
echo Reading Analysis API baslatiliyor...
echo.
echo Swagger adresi:
echo http://127.0.0.1:8000/docs
echo Telefon icin:
echo http://10.59.169.183:8000/health
echo.
echo Kolay test sayfasi:
echo http://127.0.0.1:8000/test
echo.
py -m uvicorn scripts.end_to_end_demo:app --host 0.0.0.0 --port 8000
pause
