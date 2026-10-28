# OffBeat

## Rules

- Gunakan Bahasa Indonesia untuk percakapan di sini.
- Setiap perubahan kode harus dikonfirmasi ke saya terlebih dahulu sebelum dieksekusi.
- Setiap commit harus dikonfirmasi ke saya terlebih dahulu.
- Jika ada pertanyaan terkait UI/UX, jawab dari perspektif user/pengguna.
- Kalau saya memberi saran (desain, fitur, perubahan), jangan langsung dikerjakan. Tunjukkan dulu preview (misalnya sketsa ASCII atau perbandingan sebelum/sesudah), beri argumen setuju atau tidak beserta alasannya dari sisi pengguna, lalu kita diskusikan dulu sebelum lanjut.
- Setiap mau menambahkan sesuatu (fitur, layar, dependency), buat dulu rencana tahapan dan timeline, lalu tunggu persetujuan saya.
- Kalau saya minta mencatat (misalnya "catat uji ini"), tulis di `CATATAN.md`. File itu hanya untuk catatan; jangan taruh kode atau rencana di sana.
- Commit dan push biasanya saya jalankan sendiri. Claude hanya menuliskan perintah git-nya (`git add ...`, `git commit -m "..."`, `git push`) untuk saya jalankan. Pesan commit di perintah itu tidak boleh berisi baris `Co-Authored-By` atau atribusi lain.
- Kalau saya menyuruh Claude yang commit, Claude boleh menjalankan commit sendiri dan boleh menambahkan baris `Co-Authored-By`. Push tetap hanya kalau saya suruh.

## Project

Pemutar MP3 offline untuk Android (utama, dites di Samsung A34, Android 16) dan Windows.
Flutter, `flutter_riverpod` (pakai `Notifier`), `drift` (SQLite), `just_audio`
(+ `just_audio_media_kit` di Windows). Progres per minggu ada di `NOTES.md`.

## Struktur

- `lib/core/`: tema, info app, utils. Warna dan logo hanya diatur di `theme.dart` dan `assets/logo/`.
- `lib/models/`, `lib/providers/`, `lib/screens/`, `lib/widgets/`
- `lib/services/`: scanner, audio handler, tag writer (ID3v2.4 buatan sendiri), pencarian cover/lirik
- Layar tidak boleh memakai just_audio langsung; selalu lewat `player_provider.dart`.

## Perintah

- Jalankan: `flutter run --no-dds`. Tanpa `--no-dds` muncul error DDS errno 1225 di PC ini.
- Tes: `flutter test`. Analyze: `flutter analyze`.
- adb ada di `E:\dev\Android\platform-tools` (belum masuk PATH).
- Build release + `adb install -r` makan waktu sekitar 8 menit.

## Catatan teknis

- Teks UI dalam bahasa Inggris.
- Closure untuk `Isolate.run` harus dibuat di fungsi top-level atau static. Closure dari method instance ikut membawa `this` dan bikin crash.
- Butuh internet hanya untuk pencarian cover (iTunes) dan lirik (LRCLIB). LRCLIB kadang membalas 503 kalau servernya sibuk.
