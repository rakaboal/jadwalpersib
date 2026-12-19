# 📋 PANDUAN LENGKAP: SISTEM DATA OVERRIDE SKUAD PERSIB

Panduan ini menjelaskan cara memperbarui status medis pemain (**Cedera**) dan sanksi larangan bertanding (**Sanksi**) pada web **JadwalPersib**.

---

## 💡 Konsep Utama: Sistem Hybrid Otomatis

Web ini menggunakan **Sistem Hybrid**:
1. **Otomatis Penuh (Transfermarkt & FotMob API):**
   * Seluruh **27 pemain resmi**, nomor punggung, posisi detail, kewarganegaraan, foto resmi HD, dan nilai pasar (*Market Value*) sudah **otomatis terisi dan terbarui**.
   * Anda **TIDAK PERLU** mengetik ulang 27 nama pemain.
2. **Layer Override (Khusus Cedera & Sanksi):**
   * Anda hanya perlu mengisi nama pemain yang **sedang cedera** atau **sedang terkena sanksi**.
   * Pemain yang sehat (**FIT**) akan tetap aktif secara otomatis tanpa perlu dicatat.

---

## 🛠️ Pilihan Cara Menggunakan Override

Anda dapat memilih salah satu dari 2 cara yang paling nyaman bagi Anda:

---

### CARA 1: Menggunakan File Lokal CSV (Paling Cepat di Komputer)

Cara ini paling praktis karena file sudah tersedia langsung di dalam folder proyek Anda di Mac.

1. Buka file berikut menggunakan aplikasi **Numbers**, **Microsoft Excel**, atau **TextEdit**:
   ```text
   data/override_medical_squad.csv
   ```
2. Anda akan melihat format tabel sederhana seperti berikut:

| Nama | Status | Catatan Medis / Sanksi | Estimasi Kembali |
| :--- | :---: | :--- | :--- |
| **Febri Hariyadi** | `INJURED` | Pemulihan Ligamen ACL Pasca Operasi | November 2026 |
| **Danijel Loncar** | `INJURED` | Cedera Otot | Evaluasi Tim Medis |
| **Gakuto Notsuda** | `INJURED` | Cedera Otot Betis | Evaluasi Tim Medis |
| **Marc Klok** | `FIT` | | |

3. **Cara Mengedit:**
   * **Jika ada pemain cedera baru:** Tambahkan baris baru dengan status `INJURED`, tulis jenis cederanya dan perkiraan kembali bermain.
   * **Jika ada pemain kena sanksi kartu/Komdis:** Tulis status `SUSPENDED`, tulis alasan sanksinya (contoh: *Akumulasi Kartu Kuning* atau *Sanksi Komdis 2 Laga*).
   * **Jika pemain sudah sembuh:** Ubah statusnya menjadi `FIT`, atau cukup hapus baris pemain tersebut dari file.
4. Simpan file (`Cmd + S`).
5. Klik dua kali **`Update-Data.command`** di Finder. Tunggu pratinjau dan periksa pertandingan, jumlah pemain, serta perubahan data.
6. Pilih tindakan di Terminal.

   | Pilihan | Hasil |
   | --- | --- |
   | Tekan **Enter** | Simpan di Mac saja. Situs tetap seperti semula. |
   | Ketik **BATAL** lalu Enter | Keluar tanpa mengganti file asli. |
   | Ketik **TERBITKAN** lalu Enter | Kirim dua file data Persib dan CSV skuad yang berubah ke GitHub. Cloudflare dapat langsung memperbarui situs. |

   Gunakan **TERBITKAN** hanya jika semua isi CSV boleh dilihat publik. Jika versi GitHub berbeda, ada perubahan yang sudah dipilih untuk commit, atau ada pembaruan bot saat pengiriman, periksa riwayat Git sebelum melanjutkan. Jangan paksa pengiriman. Jika pengiriman gagal setelah commit, perubahan mungkin sudah tersimpan dalam riwayat lokal. Periksa GitHub dan Cloudflare untuk memastikan hasilnya.

   Saat file data lokal diganti, lokasi cadangan sementara akan muncul di Terminal. Bila hanya waktu pembaruan yang berubah, shortcut selesai tanpa mengirim apa pun.

---

### CARA 2: Menggunakan Google Sheets (Bisa Diedit dari HP Kapan Saja)

Gunakan cara ini jika Anda ingin memperbarui kondisi skuad langsung dari HP tanpa perlu membuka laptop.

#### Langkah 1: Buat Google Sheet Baru
1. Kunjungi [sheets.new](https://sheets.new) di browser Anda.
2. Beri nama file, misalnya: `Persib Data Medis`.
3. Buat 4 kolom di baris pertama (Header):

```text
A1: Nama
B1: Status
C1: Catatan Medis / Sanksi
D1: Estimasi Kembali
```

#### Langkah 2: Isi Data Pemain yang Bermasalah Saja
Contoh pengisian baris:
* Baris 2: `Febri Hariyadi` | `INJURED` | `Pemulihan ACL` | `November 2026`
* Baris 3: `Kakang Rudianto` | `SUSPENDED` | `Akumulasi Kartu Kuning` | `Laga Terdekat`

#### Langkah 3: Publikasikan Google Sheet sebagai CSV
1. Pada menu atas Google Sheets, klik **File** $\rightarrow$ **Share (Bagikan)** $\rightarrow$ **Publish to web (Publikasikan ke web)**.
2. Di kotak dialog:
   * Tab: **Link**
   * Ganti **Entire Document** / Sheet yang digunakan.
   * Ubah format **Web page** menjadi **Comma-separated values (.csv)**.
3. Klik tombol **Publish**.
4. Salin (Copy) link URL yang dihasilkan (format link berakhiran `output=csv`).

#### Langkah 4: Hubungkan ke Proyek
Buka file `scripts/fetch_persib_live.rb` atau `scripts/sync_squad.rb`, lalu masukkan link URL tadi pada variabel:
```ruby
GOOGLE_SHEET_CSV_URL = "https://docs.google.com/spreadsheets/d/e/.../pub?output=csv"
```
*(Atau Anda cukup kirimkan link tersebut di chat, dan asisten AI akan memasangkannya untuk Anda).*

Setiap kali Anda klik **`Update-Data.command`**, skrip akan otomatis mengunduh catatan terbaru dari Google Sheets Anda!

---

## 📖 Kamus Nilai Kolom (*Reference*)

| Nama Kolom | Wajib? | Nilai yang Didukung | Keterangan |
| :--- | :---: | :--- | :--- |
| **`Nama`** | **Wajib** | Nama pemain (Contoh: `Marc Klok` atau cukup `Klok`) | Pencarian tidak sensitif huruf besar/kecil (*case-insensitive*). |
| **`Status`** | **Wajib** | `FIT`, `INJURED`, atau `SUSPENDED` | • `FIT`: Pemain bugar siap tanding.<br>• `INJURED`: Menampilkan badge merah *Cedera*.<br>• `SUSPENDED`: Menampilkan badge abu-abu *Sanksi*. |
| **`Catatan Medis / Sanksi`** | Opsional | Teks bebas (Contoh: `Cedera Hamstring`, `Akumulasi Kartu`) | Keterangan penyebab absen pemain. |
| **`Estimasi Kembali`** | Opsional | Teks bebas (Contoh: `2 Pekan`, `Pekan Depan`, `Januari 2027`) | Perkiraan tanggal/laga kembali bermain. |

---

## 👥 Daftar 27 Nama Pemain Resmi (Untuk Pencocokan Nama)

Anda dapat menggunakan nama-nama resmi berikut untuk dimasukkan ke dalam file override:

### Kiper
1. `Teja Paku Alam` (#14)
2. `Fitrah Maulana` (#81)
3. `Rhaka Syafaka` (#60)

### Bek
4. `Danijel Loncar` (#22)
5. `Gabriel Mutombo` (#3)
6. `Patricio Matricardi` (#48)
7. `Júlio César` (#4)
8. `Eliano Reijnders` (#2)
9. `Sandy Walsh` (#6)
10. `Kakang Rudianto` (#5)

### Gelandang
11. `Thom Haye` (#33)
12. `Dedi Kusnandar` (#11)
13. `Gakuto Notsuda` (#17)
14. `Marc Klok` (#23)
15. `Adam Alis` (#18)
16. `Nazriel Alfaro` (#19)
17. `Berguinho` (#97)
18. `Luciano Guaycochea` (#8)

### Penyerang / Sayap
19. `Ragnar Oratmangoen` (#77)
20. `Luka Menalo` (#9)
21. `Rafi Rasyiq` (#30)
22. `Mariano Peralta` (#10)
23. `Beckham Putra` (#7)
24. `Febri Hariyadi` (#13)
25. `Ikhwan Tanamal` (#40)
26. `Balsa Sekulic` (#99)
27. `Uilliam` (#94)

---

## ❓ Pertanyaan yang Sering Diajukan (FAQ)

**Q: Jika semua pemain dalam kondisi fit, apakah file override harus diisi?**  
A: Tidak perlu. Jika seluruh pemain sehat, kosongkan file override atau hapus barisnya. Semua pemain akan otomatis berstatus `FIT`.

**Q: Apakah nama pemain harus diketik persis 100%?**  
A: Sistem kami cerdas dan menggunakan pencocokan parsial (*substring*). Misalnya mengetik `Klok` sudah otomatis mencocokkan `Marc Klok`, atau `Sekulic` untuk `Balsa Sekulic`.

**Q: Apakah jadwal pertandingan atau klasemen akan berubah jika saya mengedit file override?**  
A: Tidak. File override hanya memengaruhi tab **Skuad** (status medis & sanksi). Jadwal dan klasemen 4 kompetisi tetap 100% otomatis diperbarui oleh FotMob API.
