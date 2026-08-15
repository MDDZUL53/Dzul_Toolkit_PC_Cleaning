DZUL TOOLKIT - PC CLEANING V2.3 - PILOT TESTED BUILD
=================================================

PERUBAHAN PENTING V2.3
----------------------
1. START_PC_CLEANING_V2.bat dipermudah:
   - launcher hanya membuka PowerShell script.
   - PC_Cleaning_V2.ps1 mengurus UAC/elevation sendiri.
   - lebih stabil jika path/folder pendrive mengandungi ruang.

2. System disk detection diperbetulkan:
   - C: dipetakan kepada disk sebenar menggunakan Get-Partition | Get-Disk.
   - tidak lagi sekadar mengambil disk pertama, yang berpotensi tersalah membaca pendrive.

3. Health report:
   - BEFORE dan AFTER disimpan sebagai fail berasingan.
   - report tidak lagi overwrite satu sama lain.

4. Microsoft Defender:
   - ErrorAction Stop digunakan.
   - jika Defender tidak tersedia kerana antivirus pihak ketiga, toolkit skip dengan amaran.
   - status Defender tidak lagi secara automatik menurunkan HEALTH rating.

5. Built-in PILOT / SELF TEST:
   - PILOT_TEST.bat
   - menu [7] dalam toolkit.
   - TIDAK melakukan cleaning.
   - semak Windows, Administrator, PowerShell, command penting, akses tulis USB,
     drive C:, system-disk mapping dan kemampuan membuat HTML report.

CARA PILOT TEST PADA PC
-----------------------
1. Copy folder toolkit ke pendrive.
2. Double-click PILOT_TEST.bat.
3. Tekan Yes pada UAC.
4. Pastikan keputusan akhir:
      PILOT RESULT: PASS
5. Jika ada FAIL, jangan jalankan cleaning dahulu. Semak log di folder Logs.

CARA CLEANING
-------------
Double-click START_PC_CLEANING_V2.bat, kemudian:
[1] QUICK CLEAN
[2] FULL CLEAN
[3] DEEP REPAIR
[4] DIAGNOSTIC
[5] DEFENDER FULL SCAN
[6] REPORTS
[7] SELF TEST

SAFE DESIGN
-----------
Tidak padam Downloads/Documents/Desktop, tidak guna registry cleaner,
tidak disable services rawak, tidak uninstall app automatik, tidak format drive,
tidak CHKDSK /F automatik dan tidak mematikan page file.


PERUBAHAN V2.3 - DEFENDER PROGRESS
----------------------------------
- Defender Quick Scan kini PILIHAN semasa QUICK/FULL CLEAN.
- Tekan Enter/Y untuk jalankan; N untuk skip dan teruskan cleaning.
- Semasa scan, shell memaparkan:
  Status: SCANNING...
  Elapsed: HH:MM:SS
  Defender CPU seconds
  Defender RAM usage
- 90% ialah progress workflow toolkit, BUKAN peratus scan Defender sebenar.
- Selepas 30 minit, toolkit beri amaran bahawa scan masih berjalan.
- Jika Microsoft Defender tidak aktif / antivirus pihak ketiga digunakan,
  scan Defender akan dilangkau dan cleaning diteruskan.


PERUBAHAN V2.3 - DIAGNOSTIC FIX
-------------------------------
Masalah: menu [4] Diagnostic pada sesetengah PC boleh kelihatan kosong.

Pembaikan:
- Diagnostic kini memaparkan setiap modul secara LIVE: 10%, 20%, 35% ... 95%.
- Tidak bergantung pada satu cmdlet sahaja.
- Drive C: guna Win32_LogicalDisk dengan fallback Get-Volume.
- System disk guna Get-Partition/Get-Disk dengan fallback Win32_DiskDrive.
- Jika Defender tidak tersedia, diagnostic terus berjalan.
- Papar Top 5 proses penggunaan RAM semasa.
- Jika mana-mana modul gagal, shell paparkan WARN/ralat tetapi TIDAK kosong/tertutup.
- Keputusan akhir HEALTHY / WARNING / CRITICAL.
- HTML report disimpan ke folder Reports.
