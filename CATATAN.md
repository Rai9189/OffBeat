# Catatan

## 2026-10-27 · Fase 5 (tema) dan Fase 6 (ringtone, fade) (sudah dites OK, belum di-commit)

- [x] Skin Default/AMOLED/Retro/Neon, warna aksen, "Color from cover", tersimpan setelah
      aplikasi dibuka ulang.
- [x] Ringtone cutter: preview, Set sebagai Phone/Notification/Alarm, Save only, fade.
- [x] Fade between songs: lagu habis sendiri, next/previous, tersimpan.

Batasan yang diketahui:
- Warna notifikasi tetap oranye (dipasang sekali saat aplikasi dibuka).
- Ringtone SIM 2 di HP dual SIM mungkin tidak ikut berubah (belum dicek).

Belum dites:
- [ ] Windows: Speed, Pitch, skin/aksen, Fade between songs.
- [ ] Preview ringtone sekarang ikut fade kalau switch "Fade in & out" nyala.

## Ide fitur baru (nanti)

- Tampilan Album & Artist.
- Format FLAC/M4A/OGG/WAV (sekarang hanya MP3).
- Statistik putar (paling sering diputar, terakhir diputar).
- Widget home screen.
- Sinkronisasi HP ↔ laptop lewat Wi-Fi lokal.
- Crossfade sungguhan (dua lagu bertumpuk).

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

## 2026-10-27 · Fase 4: Sound (belum selesai, belum di-commit)

Layar Sound ada di Now Playing → ≋. Isinya Speed, Pitch, Bass boost, dan Equalizer
(preset HP + slider per band). Semua setelan berlaku untuk semua lagu dan disimpan.

Hasil uji di Samsung A34 (headset Bluetooth):
- Equalizer: bekerja jelas.
- Bass boost bawaan Android (NXP): hampir tidak terasa. Diganti dengan menaikkan band
  rendah EQ (≤ 250 Hz); cara ini terasa jelas.
- Reverb: maksimal pun lemah (batas Android). **Dihapus** atas keputusan kamu.
- Speed & pitch: bekerja, tersimpan setelah aplikasi dibuka ulang. Di satu lagu musik
  latarnya terdengar pecah, di lagu lain aman, jadi kemungkinan karena lagunya.

Masalah yang masih terbuka:
- Setelah aplikasi ditutup lalu dibuka dan lagu diputar, bass boost/EQ terdengar
  "lumayan" tapi belum sama persis dengan saat slider digeser sendiri.
  - Sudah diperbaiki: (1) equalizer OffBeat diberi prioritas lebih tinggi; (2) setelan
    dipasang ulang 1 detik setelah lagu mulai; (3) equalizer dimatikan lalu dinyalakan
    supaya perintah "nyalakan" tidak dilewati Android.
  - Dugaan sisa: jalur audio Bluetooth siap lebih dari 1 detik, jadi Android memindahkan
    efek setelah setelan dipasang ulang. Belum dicek di log (pemeriksa perintah sedang error).

Uji berikutnya (Claude bisa membaca status equalizer lewat adb saat lagu diputar):
- [ ] Bass boost 100% → tutup aplikasi → buka → putar lagu tanpa buka Sound. Bass sama
      kuat dengan saat digeser sendiri?
- [ ] Pause → play lagi, dan pindah ke lagu berikutnya. Suara tetap sama?
- [ ] Coba juga tanpa Bluetooth (speaker HP atau headset kabel), untuk membandingkan.
- [ ] Windows: Speed dan Pitch bekerja (belum pernah dites).

## 2026-10-29 · EQ/bass setelah restart (sudah diperbaiki, sudah dites OK)

Penyebab: equalizer Samsung (NXP) mengabaikan level band yang sama dengan sebelumnya.
Setelah Android membuat ulang jalur audio, filter lamanya tertinggal. Dugaan lama soal
jalur Bluetooth salah: lewat adb terlihat equalizer menyala dan dipegang OffBeat.

- [x] Bass 100% → tutup app → buka → putar tanpa buka Sound → geser 90% → 100%: bass
      tidak berubah.
- [x] Geser Bass melewati 0% saat EQ mati: suara tidak hilang.

Batas yang tersisa (dari equalizer Samsung, bukan dari OffBeat):
- Bunyi "tek" saat EQ dinyalakan/dimatikan. Tetap terdengar walau volume sedang 0, jadi
  tidak bisa ditutupi dengan meredam volume (sudah dicoba, dibatalkan).
- Sedikit tersendat saat menggeser slider. Mengirim lebih jarang terasa bertahap
  (sudah dicoba, dibatalkan).
- Suara sedikit "mendem" selama EQ menyala, juga saat semua band 0.

## 2026-10-29 · Perombakan UI (sudah dites OK)

- [x] Now Playing: animasi cover mulus di mode profile (di mode debug sedikit patah).
- [x] Seek bar menebal saat disentuh, ♡ di samping judul masuk ke Favorites, judul
      panjang terpotong 2 baris.
- [x] Change cover: sheet dengan Choose from gallery, Search online, Remove cover.
- [x] Migrasi database v3 (dicek lewat adb): 183 lagu, 3 favorit, jumlah putar, dan
      playlist "Anjay" (4 lagu) utuh; scan ulang setelah migrasi selesai.
