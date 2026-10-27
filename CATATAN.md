# Catatan

## 2026-10-27 · Perbaikan pencarian lirik (belum dites, belum di-commit)

Masalah: pencarian lirik lagu "Air Supply - Two Less Lonely People in the World (Lyrics)"
(artis "AyeLyrics") gagal dengan HTTP 503.

Yang sudah diubah:
- Kalau LRCLIB sibuk (503), aplikasi menunggu 2 detik lalu mencoba sekali lagi.
  Kalau masih gagal, pesannya "The lyrics server is busy", bukan lagi "cek internet".
- Teks dalam kurung seperti `(Lyrics)` dan `[Official Video]` dihapus dari kata kunci
  pencarian lirik dan cover.

Uji di HP:
- [ ] Edit Song lagu Air Supply → Search lyrics. Kotak pencarian tidak lagi berisi "(Lyrics)".
- [ ] Kalau hasilnya kosong, hapus "AyeLyrics" dari kotak pencarian. Lagunya harus ketemu.
- [ ] Search cover pada lagu yang sama juga tanpa "(Lyrics)".

## 2026-10-27 · Bug: edit lewat Now Playing (sudah diperbaiki, sudah dites OK)

Gejala: setelah Save dari ⋮ di Now Playing, judul di Now Playing tidak berubah. Edit Song yang
dibuka lagu dari situ error "Couldn't read this file" (mencari nama file lama).
Penyebab: antrean pemutar menyimpan salinan lagu lama dan tidak ikut diperbarui setelah Save.
Perbaikan: setelah Save, lagu di antrean diganti data baru. Lagu yang sedang diputar dimuat
ulang di posisi yang sama, jadi ada jeda singkat.

Uji di HP:
- [x] Putar lagu → Now Playing → ⋮ → Edit → ubah judul saja → Save. Judul di Now Playing
      dan notifikasi langsung berubah.
- [x] Ulangi, kali ini ganti juga "File name". Edit Song bisa dibuka lagi tanpa error,
      lagu tetap jalan dari posisi yang sama.
- [x] Next/Previous di antrean tetap normal setelah edit.

## 2026-10-27 · Bug: hapus lewat multi-select tidak jalan (sudah diperbaiki, sudah dites OK)

Penyebab: bar multi-select langsung hilang sebelum dialog "Delete N songs?" dijawab, jadi
setelah konfirmasi aksinya berhenti diam-diam. "Add to playlist" lewat multi-select kena juga.
Perbaikan: bar menunggu aksi selesai baru keluar dari mode pilih.

Uji di HP:
- [x] Tekan lama → pilih 2+ lagu (yang tidak penting) → Delete → konfirmasi. Lagu hilang dan
      muncul "Deleted N songs".
- [x] Pilih beberapa lagu → Add to playlist → pilih playlist. Lagu masuk ke playlist.

## Tes fase 3 (sudah dites OK)

- [x] ⋮ → Edit tags & details (minta izin "All files access" dulu) → ubah judul/artis → Save.
      Library dan Now Playing ikut berubah.
- [x] Cover: Choose image / Search online (iTunes, Google Images) → Crop → Done → Save.
- [x] Ganti nama file lewat "File name". Playlist dan favorit tetap ada.
- [x] Search lyrics → Save → Show lyrics di Now Playing.
- [x] Buka lagu yang sudah diedit di aplikasi musik lain. Tag, cover, dan lirik sama.
- [x] Hapus dari perangkat (lewat ⋮ dan multi-select).
