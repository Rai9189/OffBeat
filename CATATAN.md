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

## 2026-11-25 · UI/UX yang belum diperbarui (ingatkan)

19 item UI/UX selesai semua (2026-12-11). Tinggal dites di HP:
- [ ] Equalizer sekarang selalu menyala (agar tidak bunyi "tek"). Catatan lama bilang EQ
      Samsung membuat suara sedikit "mendem" saat menyala, juga di 0. Bandingkan suara
      dengan EQ mati sebelum dan sesudah versi ini.
- [ ] Delete dari menu ⋮, geser antar tab di Home (ada rak geser), crossfade, pilih foto latar.

## 2026-11-26 · Hasil review aplikasi (ingatkan, revisi nanti)

Kesimpulan: fitur bertambah lebih cepat daripada yang sempat diamankan dan dites.
Fokus berikutnya menstabilkan, bukan menambah fitur.

Paling mendesak:
- [ ] Sekitar 140 file (±7.500 baris) belum di-commit, dari banyak sesi. Commit per tema lalu
      push sebelum fitur baru.
- [ ] Daftar tes HP di NOTES.md masih terbuka: layar mati 30 menit, telepon masuk, headset
      dicabut, tutup paksa, 500+ lagu, tanpa internet. Ditambah 19 butir UI, light mode, dan
      cek EQ "mendem" di catatan 2026-11-25.

Masalah desain:
- [ ] Favorit, playlist, jumlah putar, koreksi romaji, dan lagu tersembunyi terikat pada
      path file. Ganti nama/pindah file di luar OffBeat = datanya hilang. Koreksi romaji
      sudah hilang saat .mp3 berubah jadi .m4a.
- [ ] Backup hanya playlist. Favorit, riwayat, Replay, koreksi romaji, dan pengaturan tidak
      ikut.
- [ ] Tidak ada cek kesehatan library. File rusak/menyamar baru ketahuan kebetulan. File
      cadangan XMusic (.wav berisi ZIP) ikut terdaftar sebagai lagu.

Kode:
- [ ] File besar: edit_song_screen (981 baris), home_screen (909), settings_screen (907),
      lyrics_view (851).
- [ ] Kode YouTube tertanam tapi dimatikan (onlineFeaturesReady = false): hapus atau biarkan.
- [ ] Windows tertinggal: romaji kanji dan perbaikan .mp3 palsu hanya di Android, banyak fitur
      belum dites di Windows. Putuskan Windows target sungguhan atau tidak.

Fitur yang layak (urut): identitas lagu yang stabil, backup & restore lengkap, cek library,
"Playing from …" di Now Playing. Belum disarankan: sinkronisasi HP ↔ laptop, equalizer
sendiri, fitur online.

Kebiasaan: fitur yang menyentuh file lagu dicek dari HP (cadangkan dulu, bandingkan hash
audio) sebelum dianggap selesai.

Belum dites di HP dari sesi 2026-11-26:
- [ ] Edit 3 lagu .mp3 palsu sisanya (ONE OK ROCK, Super Sentai VS, In This Shirt) → jadi
      .m4a, tag tidak dobel.
- [ ] "Up" masih ada di library setelah scan ulang.
- [ ] Fix romaji pilih per kata (剣 → tsurugi).
- [ ] Mode lirik pindah lagu tanpa cover berkedip.
- [ ] Tombol ♡ dan ✕ di panel media.
- [ ] MachineGun Kiss bisa diputar setelah scan ulang.

## 2026-11-26 · Sesi sore, berhenti di tengah (ingatkan, lanjutkan)

Selesai hari ini (belum di-commit, sekitar 45 file): data tetap ikut saat file di-rename atau
dipindah, backup & restore lengkap, pemecahan file besar, kode YouTube dihapus, sync Wi-Fi
HP ↔ laptop, Check library, edit tag WAV, "Playing from" di Now Playing, pengaturan hasil
restore langsung berlaku.

Sedang dikerjakan saat berhenti:
- [x] (beres, dites 2026-11-26) Fix di Check library gagal: "RangeError (end) … 4293838". Remux di HP berhasil; yang
      gagal penulisan tag ke .m4a hasil remux. Penyebab sudah ketemu dan sudah diperbaiki di
      kode, tes yang meniru kasusnya sudah ditulis. Tinggal: betulkan angka offset di tes itu,
      jalankan semua tes, build APK, lalu Fix lagi di HP. File asli 3 lagu .mp3 palsu belum
      berubah; cadangan "In This Shirt" ada di scratchpad sesi.
- [x] (beres, dites dengan laptop tiruan) Sync: HP tidak menemukan laptop karena laptop tersambung ke hotspot HP, sementara HP
      memakai data seluler. Sudah diperbaiki di APK yang terpasang sekarang, belum dicoba.

Belum dites di HP:
- [ ] Sync dengan OffBeat laptop sungguhan (dengan laptop tiruan sudah OK).
- [x] Fix 3 lagu .mp3 palsu: jadi .m4a, cover dan judul tetap ada, bisa diputar.
- [ ] Hide file AutoBackup/AutoPlaylist (.wav berisi ZIP dari XMusic) lewat Check library.
- [ ] Edit tag satu lagu WAV, cek di OffBeat dan di player Samsung.
- [x] "Playing from" tampil (dicek dari pencarian; playlist dan album belum).
- [ ] Back up everything lalu restore.
- [ ] Rename lagu favorit lewat file manager, scan ulang: favorit, playlist, Replay tetap ada.
- [ ] Versi laptop masih build lama (sebelum Check library, WAV, Playing from).

## 2026-11-26 · EQ di laptop (dilewati dulu)

- [ ] EQ dan bass belum ada di laptop. Plugin pemutar laptop (just_audio_media_kit)
      menyembunyikan pemutar mpv-nya, jadi filter equalizer tidak bisa dipasang dari OffBeat.
      Jalannya: salinan sendiri (fork) plugin itu di dalam proyek, ±3–4 jam. Kekurangannya,
      kalau plugin aslinya diperbarui, salinan harus diperbarui manual. Diputuskan: lewati dulu.

## 2026-11-26 · Tes HP ↔ laptop (malam)

- [x] Sync dengan OffBeat laptop sungguhan: "got 1 playlist, 4 plays".
- [x] Salin laptop → HP: 1 lagu ke Music/OffBeat, MD5 sama dengan aslinya.
- [x] Kirim HP → laptop: 20.000.mp3 ke Music\OffBeat, MD5 sama, langsung masuk library laptop.
- [x] Romaji Rewrite The Story di laptop sama dengan HP (bacaan ikut lewat sync, 30 baris).
- [x] Kontrol media Windows: offbeat.exe terdaftar dengan judul, artis, status, dan sampul.
- [ ] Daftar "Only on laptop" belum berkurang setelah lagu disalin (sudah diperbaiki di kode,
      APK baru dipasang; versi laptop perlu build ulang saat OffBeat laptop ditutup).
- [ ] Belum dicoba langsung oleh pengguna: tombol media keyboard saat jendela lain di depan,
      Fix .mp3 palsu di laptop.

## 2026-12-08 · Laptop: perbaikan dan rapikan UI (build release baru, belum dites, belum di-commit)

Bug yang diperbaiki:
- [ ] Shuffle: judul ganti tapi yang terdengar lagu sebelumnya. Penyebab: plugin pemutar
      Windows menaruh lagu yang disisipkan di akhir antrean. Juga kena Play next dan batal hapus.
- [ ] Save di Edit song gagal untuk lagu yang sedang dimuat (Flashback). Penyebab: Windows
      tidak mengizinkan file yang sedang dibuka pemutar ditimpa. Sekarang file dilepas sebentar,
      disimpan, lalu dimuat lagi di detik yang sama. Cek saat diputar dan saat dijeda.
- [ ] Replay: → / ← sekarang pindah kartu, bukan memajukan lagu.
- [ ] Sidebar: buka playlist dari sidebar menyorot Playlists, bukan Settings.

Shortcut dan volume:
- [ ] ? buka/tutup daftar shortcut (tidak menumpuk).
- [ ] Hover bar volume menampilkan persen; popup di Now Playing juga pakai %.
- [ ] Sync lyrics: Enter = TAP, Backspace = undo, Space = play/pause.

Tampilan:
- [ ] Edit song: latar cover buram, cover besar di kiri + info lagu (format, durasi, ukuran,
      diputar, ditambahkan), Year/Track/Disc satu baris, cuplikan 4 baris lirik.
- [ ] Editor lirik dan Sync lyrics: satu kolom di tengah, tombol tidak melebar.
- [ ] Artists: kartu lebih kecil, nama panjang 2 baris.
- [ ] Library: kolom Album, Plays 0 jadi "—".
- [ ] Playlist: baris lebih pendek, "Remove from playlist" di menu ⋮ dan klik kanan.
- [ ] Settings: semua halaman dibatasi lebarnya, "Spin the cover" disembunyikan di laptop,
      crossfade punya slider "Length".

Lain-lain:
- RAM build baru: 177–212 MB (proses) + 89–119 MB GPU, tanpa lagu diputar.

## 2026-12-09 · Romaji laptop, Find original lyrics, Download, animasi lirik (build release laptop, belum di-commit)

Romaji di laptop:
- [ ] Kanji di romaji laptop terbaca (contoh Kakusei: *negai tsuzukeru nara*). Penyebab sebelumnya:
      laptop tidak punya bahasa Jepang, jadi pembaca Windows kosong. Sekarang memakai MeCab
      dengan kamus yang sama seperti di HP (dibangun sendiri dari kode sumbernya).
- Catatan: build Windows pertama butuh internet dan ±5 menit lebih lama; folder aplikasi
  laptop ±57 MB lebih besar.

Find original lyrics:
- [ ] Lagu dengan lirik romaji menampilkan "These lyrics look like romaji · Find original".
- [ ] Hasil hanya versi berhuruf asli, yang durasinya sama paling atas.
- [ ] Terjemahan ikut pindah kalau jumlah baris sama; kalau beda, muncul "Translation won't fit".
- [ ] Undo mengembalikan lirik lama.
- [ ] ✕ menyembunyikan petunjuk untuk lagu itu.
- [ ] Edit › Lyrics › Search: pilihan "Original script" aktif sendiri untuk lirik romaji.

Animasi lirik:
- [ ] Ganti あ / A / あA dan 文A: teks memudar, tinggi baris berubah halus, baris yang
      dinyanyikan tetap di tempat.

Download (laptop):
- [x] Unduh lewat link dan pencarian berhasil (dicoba pengguna).
- [ ] Tampilan baru: thumbnail, label Audio/Video, klik thumbnail membuka YouTube.
- [ ] Panel Downloads di kanan (di atas hasil kalau jendela sempit): Play, Edit, Try again,
      Clear finished.
- [ ] ⋮ › Download & edit membuka Edit song setelah selesai.
- [ ] Settings › Library › Edit after downloading (mati secara default).
- [ ] Lagu unduhan disalin ke HP lewat Settings › Sync › Copy here.
- Catatan: pertama kali dipakai mengunduh yt-dlp dan deno (±65 MB); tanpa ffmpeg.

Belum:
- Semua perubahan sejak commit 2281c67 belum di-commit (termasuk perbaikan 2026-12-08).
- Versi HP belum di-build dan belum dipasang di A34.

## 2026-12-09 · Karaoke AI, m4a, rapikan UI laptop (build release laptop, belum di-commit)

Belum selesai (lanjutkan nanti):
- [ ] Layar yang lebih besar: tampilan terasa tidak berubah, terutama Settings.
      Halaman yang perlu dicek di jendela besar: Home, Library, Favorites, Playlist,
      semua halaman Settings, Download, Now Playing.
- Tabel lagu: isi Title dan Artist tetap rata kiri untuk sekarang (judul kolom rata tengah).

Perlu dites:
- [ ] Karaoke AI di laptop, termasuk lagu m4a hasil unduhan (contoh TRANSFORMERS EVO).
- [ ] Pilih banyak lagu: Ctrl+klik, Shift+klik, Ctrl+A, Esc.
- [ ] Animasi bar pilihan dan pindah tab Songs/Albums/Artists/Folders.
- [ ] Playlist: Change cover (cover lagu, gambar sendiri, kembali ke lagu pertama);
      urutan diubah dengan menyeret baris.
- [ ] Favorites dan Playlist: Suggested (10 lagu, Show more), latar blur cover.
- [ ] Settings › Performance & storage: Reduce animations, Clear karaoke songs,
      Remove karaoke model.
- [ ] About: angka library, Top artist/Top song, Open data folder.
- [ ] Cover di Home lebih tajam.

## 2026-12-09 (sore) · Layar besar, klik kanan, halaman lirik (build release laptop, belum di-commit)

Dicek sambil pakai aplikasi:
- [ ] Settings di monitor besar: isi dan judul halaman ada di tengah kolom kanan,
      tidak ada lagi ruang kosong menumpuk di kanan. (Di laptop ini tidak berubah,
      skala Windows 125% membuat lebarnya cuma 1536 px.)
- [ ] Download: kolom cari tidak lebih dari 900 px.
- [ ] Now Playing: klik kanan di mana saja membuka menu lagu di posisi kursor.
      Catatan: klik kanan di atas tombol juga membuka menu.
- [ ] Lyrics, Sync lyrics, Add translation: latar cover buram dan nama lagu di judul.
- [ ] Sync lyrics: sorotan baris "next" agak samar di atas latar cover, perlu dibuat
      lebih jelas atau tidak?
- [ ] Add translation: lirik asli di kiri, kotak terjemahan di kanan; status per bait
      berupa kalimat ("4 of 4 lines", "4 lines, the translation has 3").
- [ ] Belum dicek di monitor besar sungguhan; ukuran monitor dan skala Windows akan
      diinfokan nanti.

## 2026-12-09 (malam) · Your versions dan Featuring (build release laptop, belum di-commit)

Dicek sambil pakai aplikasi:
- [ ] Edit song › Version: bagian YOUR VERSIONS. Version custom tetap ada setelah lagunya
      diganti ke None dan di-Save. ✕ hanya muncul di version yang tidak dipakai lagu mana pun.
- [ ] Edit song › Featuring (hanya file MP3): isi "Pitbull", Save, lalu daftar lagu,
      mini player, Now Playing, menu lagu, dan kartu Home menampilkan "Artis ft. Pitbull".
- [ ] Halaman Artists tetap mengelompokkan lagu itu ke artis utama saja.
- [ ] Cari "Pitbull" di Library menemukan lagunya.
- [ ] Featuring ikut terbawa ke HP lewat Sync (tersimpan di file MP3).
- [ ] Featuring dan Version di lagu M4A (hasil unduhan) tersimpan, tetap ada setelah
      OffBeat dibuka ulang, dan lagunya masih bisa diputar sampai habis.
- [ ] Featuring di lagu WAV.
- [ ] Version di lagu FLAC terbaca lagi setelah di-Save (sebelumnya terlihat hilang).
- Catatan: Featuring di FLAC belum bisa (ditunda).

## 2026-12-09 (malam) · Uji ketahanan di laptop (build release)

Semua data dibackup dulu ke `E:\OffBeat_backup_2026-12-09`, lalu dipulihkan setelah uji (musik dicek checksum, identik).

Lolos:
- Spam: 200x pindah halaman, 120x skip, 100x play/pause, 210x seek, 40x buka/tutup Now Playing, 400 tombol acak, 64x ubah ukuran jendela.
- Edit lagu yang sedang diputar (MP3 dan M4A): tersimpan, lagu tetap jalan, audio identik byte per byte.
- Teks aneh di Featuring/Album (emoji, Jepang, Arab, 500 huruf): tersimpan dan tampil benar.
- Hapus lagu yang sedang diputar: pindah ke lagu berikutnya.
- File rusak (0 byte, acak, teks, terpotong, tag ID3 rusak): masuk library, dilewati saat diputar dengan pesan, tidak loop.
- File read-only: "Couldn't save. The file may be in use or read-only."
- Rescan 5x beruntun, folder 25 tingkat, nama file emoji panjang.
- Playlist nama aneh + 172 lagu, hapus playlist saat diputar.
- Mati paksa saat memutar: database utuh, lagu terakhir dan posisi diingat.
- Equalizer, speed, pitch, karaoke dispam: aman. Sleep timer aman.
- 10 menit, 30 lagu di Now Playing + lirik: memori stabil ~270 MB (puncak 391 MB). Tidak bocor.

Temuan:
- [x] Next/Previous tidak pindah lagu saat repeat-one aktif (lagu cuma diulang).
- [x] Save diklik cepat beruntun: tersimpan, tapi muncul pesan palsu "Couldn't save".
- [x] Nama playlist panjang tidak dipotong di menu dan dialog hapus.
- [x] Semua lagu disembunyikan: Home menampilkan "Welcome / Scan my music", Library bilang "No songs match. Try another word".
- [x] Undo setelah Hide hilang tertimpa notifikasi lain.
  (Diperbaiki 2026-12-09, dicek di build release: Next pindah lagu dan repeat-one tetap aktif, lagu diulang saat habis; semua lagu disembunyikan → "All your songs are hidden" + tombol "Show hidden songs"; Undo tidak tertimpa.)
- [ ] File dengan tag ID3 rusak dapat judul sampah ("helloTXXX").
- [ ] Year menerima 99999.
- Catatan: spam tombol sempat membuat memori ~1 GB, turun lagi sendiri ke ~470-730 MB.

## 2026-12-11 · Pesan error ramah, layar besar 1920x1080 (build release laptop + APK di A34, belum di-commit)
Untuk direview nanti.

Pesan error:
- [ ] Wi-Fi mati → download, cari di Download, cari cover, cari lirik: pesannya jelas ("No internet connection…"), tidak ada teks teknis.

Layar besar (monitor 1920x1080, scale 100%): Home, Library, Favorites, Playlists, Now Playing, Edit song, semua Settings, Download sudah dicek, rapi.
- [ ] Halaman File (Edit song › File): di laptop isinya di tengah dalam panel, latar cover blur, nama lagu di bar atas. Di HP tetap seperti dulu.
- [ ] Download: kotak cari dan hasil pencarian di tengah, sejajar dengan "Find a song".
- [ ] Daftar download di kanan: lagu yang sudah "Saved" memakai cover dari library (belum terlihat, perlu download satu lagu).
- [ ] Now Playing: scrollbar lirik tidak muncul lagi; scroll dan klik baris lirik tetap jalan.
- [ ] HP: cek halaman File dan lirik di Now Playing tidak berubah/aneh.

Perbedaan Windows dan HP:
- Hanya Windows: Download (YouTube/SoundCloud) + "Edit after downloading", Karaoke AI, slider volume, shortcut keyboard, klik kanan, satu jendela saja, layar/laptop tetap menyala saat memutar, Open data folder, laptop yang menampilkan kode Sync.
- Hanya HP: Set as ringtone, widget layar utama, browser di dalam aplikasi untuk Google cover/lirik, HP yang memasukkan kode Sync.
- Beda cara: equalizer (mpv di laptop, Android di HP), romaji (MeCab di laptop, bawaan Android di HP), tata letak (sidebar + tabel di laptop, tab bawah di HP).
