import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

// ---------------------------------------------------------------------------
// Language metadata
// ---------------------------------------------------------------------------

class LanguageInfo {
  final String code;
  final String nativeName;
  final String englishName;
  final String flag;
  final bool builtIn;
  final bool rtl;

  const LanguageInfo({
    required this.code,
    required this.nativeName,
    required this.englishName,
    required this.flag,
    this.builtIn = false,
    this.rtl = false,
  });

  bool get isDownloadable => !builtIn;
  String get displayName => '$flag $nativeName';
}

const List<LanguageInfo> kBuiltInLanguages = [
  LanguageInfo(code: 'tr', nativeName: 'Türkçe', englishName: 'Turkish', flag: '🇹🇷', builtIn: true),
  LanguageInfo(code: 'de', nativeName: 'Deutsch', englishName: 'German', flag: '🇩🇪', builtIn: true),
  LanguageInfo(code: 'en', nativeName: 'English', englishName: 'English', flag: '🇬🇧', builtIn: true),
];

const List<LanguageInfo> kDownloadableLanguages = [
  LanguageInfo(code: 'fr', nativeName: 'Français', englishName: 'French', flag: '🇫🇷'),
  LanguageInfo(code: 'es', nativeName: 'Español', englishName: 'Spanish', flag: '🇪🇸'),
  LanguageInfo(code: 'ru', nativeName: 'Русский', englishName: 'Russian', flag: '🇷🇺'),
  LanguageInfo(code: 'ar', nativeName: 'العربية', englishName: 'Arabic', flag: '🇸🇦', rtl: true),
];

LanguageInfo? languageInfoForCode(String code) {
  for (final l in kBuiltInLanguages) {
    if (l.code == code) return l;
  }
  for (final l in kDownloadableLanguages) {
    if (l.code == code) return l;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Built-in translations (Turkish / German / English)
// ---------------------------------------------------------------------------

const Map<String, String> kTrStrings = {
  'app_tagline': "Aile, Ev, Kapı & Yol Güvenlik Merkezi",
  'login_title': "Aile Hesabı Girişi",
  'login_phone_label': "Telefon Numaranız (İsteğe Bağlı)",
  'login_code_label': "Aile Grup Kodu",
  'login_gdpr': "DSGVO / Açık Rıza ve Konum Paylaşımı Şartlarını Onaylıyorum",
  'login_button': "Hemen Giriş Yap",
  'home_title': "Kayıtlılar",
  'tooltip_safety_tools': "Küresel Güvenlik Araçları",
  'tooltip_admin_center': "Yönetici Kontrol Merkezi",
  'tooltip_general_settings': "Genel Ayarlar",
  'tooltip_share_app': "Uygulamayı Paylaş / Davet Et",
  'tooltip_user_manual': "Kullanma Kılavuzu",
  'tooltip_more': "Diğer",
  'exit_lock_button': "Çıkış / Kilitle",
  'fab_add': "Ekle",
  'filter_all': "Tümü",
  'cat_kisi': "Kişiler",
  'cat_evIci': "Ev İçi",
  'default_ev_ici_camera_name': "Ev İçi Kamera",
  'cat_evKapisi': "Ev Kapısı",
  'cat_araba': "Araba",
  'cat_laptopPc': "Laptop / PC",
  'cat_cepTelefonu': "Cep Telefonu",
  'item_menu_14': "14 Menü",
  'item_menu_14_protect': "14 Menü + Koruma",
  'item_battery': "Pil: %{battery}",
  'exit_dialog_title': "Çıkış / Kilitle",
  'exit_lock_close_title': "Kilitle ve Kapat",
  'exit_lock_close_sub': "Uygulamayı kilitler ve SystemNavigator.pop() ile kapatır.",
  'exit_logout_title': "Oturumu Kapat ve Kilitle",
  'exit_logout_sub': "Aile oturumunu sonlandırır ve giriş ekranına döner.",
  'exit_reset_title': "Oturum Verilerini Sıfırla",
  'exit_reset_sub': "Oturumu kapatır, yerel kayıtları ve kilit ayarlarını temizler.",
  'generic_ok': "Tamam",
  'generic_cancel': "İptal",
  'generic_save': "Kaydet",
  'generic_close': "Kapat",
  'alarm_stop': "Alarmı Durdur",
  'alarm_stop_close': "Alarmı Durdur / Kapat",
  'incoming_duress_title': "Acil Durum / Gizli İmdat (DURESS)",
  'incoming_alarm_title': "Yönetici Toplu Alarmı",
  'incoming_broadcast_title': "Yönetici Duyurusu",
  'incoming_sos_title': "Acil SOS: {sender}",
  'incoming_sos_empty': "Acil durum bildirimi alındı.",
  'incoming_duress_body': "{sender} sessiz imdat sinyali gönderdi!\n{detail}\n{location}",
  'incoming_duress_sos_priority': "Yüksek öncelikli SOS çağrısı alındı.",
  'incoming_duress_gps_label': "Canlı GPS güncellemesi:",
  'incoming_location': "Konum: {coords}",
  'incoming_no_location': "Konum alınamadı.",
  'device_alarm_title': "🚨 CİHAZ ALARMI",
  'device_alarm_default': "Uzaktan yüksek sesli alarm çalıyor!",
  'device_lock_title': "🔒 CİHAZ KİLİTLENDİ / KAYIP",
  'device_lock_default': "Bu cihaz kayıp olarak bildirildi. Lütfen bulan kişi ailemizle iletişime geçsin.",
  'device_unlock_button': "Kilidi Aç",
  'add_dialog_title': "Yeni Kişi / Ev / Kapı / Araç / Laptop / Telefon Ekle",
  'add_category_label': "Kategori Seçin",
  'add_cat_kisi': "Kişiler (Kişi / Aile Üyesi)",
  'add_cat_evIci': "Ev İçi / İş Yeri Kamerası",
  'add_cat_evKapisi': "Ev Kapısı Kamerası",
  'add_cat_araba': "Araba / Dashcam Kamerası",
  'add_cat_laptopPc': "Laptop / PC (Uzaktan Kamera + Çalınma Takibi)",
  'add_cat_cepTelefonu': "Cep Telefonu (Uzaktan Kamera + Çalınma Takibi)",
  'add_name_label': "Adı (Örn: Salon Kamerası, Araba 2)",
  'add_location_label': "Konum / Açıklama",
  'add_camera_label': "Kamera RTSP/HTTP/WebRTC Linki veya Tel No",
  'add_default_subtitle': "Kayıtlı Cihaz",
  'add_default_status': "Aktif",
  'settings_title': "Genel Uygulama Ayarları",
  'settings_group_title': "1. Aile Grubu & Roller",
  'settings_group_line': "Yönetici: +49 170 0000000 • Davet Kodu: {code}",
  'settings_gps_title': "2. GPS & Pil Optimizasyonu",
  'gps_5': "5 Saniye (Canlı Takip)",
  'gps_30': "30 Saniye (Dengeli)",
  'gps_120': "2 Dakika (Tasarruf)",
  'settings_sos': "3. Sessiz Modu Delen SOS Alarmı",
  'settings_camera': "4. Kamera & Ağ (RTSP / ONVIF / WireGuard)",
  'settings_camera_sub': "Uzaktan erişim tüneli ve donanım hızlandırma aktif",
  'settings_travel': "5. İzin & Seyahat Otomasyonu",
  'settings_ghost': "6. DSGVO Süreli Gizlilik / Mola Modu",
  'settings_cache': "7. Çevrimdışı Önbellek & Şifreli Kasa",
  'settings_cache_sub': "Flutter Secure Storage Aktif",
  'lock_section_title': "Uygulama Kilidi & Biyometrik Güvenlik",
  'lock_bio_available': "Biyometrik donanım (parmak izi / yüz tanıma) kullanılabilir.",
  'lock_bio_unavailable': "Biyometrik donanım bu cihazda kullanılamıyor veya kayıtlı değil.",
  'lock_active_mode': "Aktif Mod: {mode}",
  'lock_pin_status': "PİN Kodu: {pin} • Gizli İmdat PİN: {duress}",
  'lock_pin_not_set': "Belirlenmedi",
  'lock_pin_set': "Belirlendi ({digits} hane)",
  'lock_duress_off': "Kapalı",
  'lock_duress_on': "Aktif",
  'lock_info_text': "3 hatalı PİN denemesinde ön kamera sessizce fotoğraf çeker ve /storage/emulated/0/Download/Family-R/ klasörüne kaydeder. Gizli imdat PİN kodu girildiğinde uygulama normal açılır, arka planda aileye yüksek öncelikli SOS ve canlı GPS gönderilir.",
  'lock_set_pin': "PİN Kodu Belirle",
  'lock_change_pin': "PİN Kodunu Değiştir",
  'lock_set_duress': "Gizli İmdat PİN Belirle",
  'lock_change_duress': "Gizli İmdat PİN Değiştir / Kaldır",
  'lock_test_bio': "Biyometrik Test Et",
  'lock_mode_none': "Hiçbiri (Doğrudan Giriş - Varsayılan)",
  'lock_mode_pin': "PİN Kodu ile Giriş",
  'lock_mode_bio': "Parmak İzi / Yüz Tanıma (Biyometrik)",
  'lock_mode_pin_bio': "PİN + Biyometrik Birlikte",
  'lock_short_none': "Kilitsiz",
  'lock_short_pin': "PİN Kodu",
  'lock_short_bio': "Biyometrik",
  'lock_short_pin_bio': "PİN + Biyometrik",
  'lock_pin_dialog_title': "Uygulama PİN Kodu Belirle / Değiştir",
  'lock_pin_label': "Uygulama PİN Kodu",
  'lock_pin_helper': "Boş bırakırsanız kaldırılır (4-8 hane)",
  'lock_pin_rule': "4-8 haneli sayı",
  'lock_pin_confirm_label': "{label} (Tekrar)",
  'lock_pin_err_format': "PİN 4-8 haneli sayı olmalı.",
  'lock_pin_err_match': "PİN kodları eşleşmiyor.",
  'lock_pin_err_same_duress': "Gizli imdat PİN kodu normal PİN ile aynı olamaz.",
  'lock_pin_saved': "Uygulama PİN kodu kaydedildi.",
  'lock_duress_dialog_title': "Gizli İmdat (Duress) PİN Kodu",
  'lock_duress_label': "Gizli İmdat PİN Kodu",
  'lock_duress_removed': "Gizli imdat PİN kodu kaldırıldı.",
  'lock_duress_saved': "Gizli imdat PİN kodu kaydedildi. Bu PİN girildiğinde uygulama açılır ve aileye sessiz SOS + canlı GPS gönderilir.",
  'lock_bio_unavailable_mode': "Bu cihazda biyometrik doğrulama kullanılamıyor. PİN kodu veya PİN + Biyometrik seçin.",
  'lock_bio_fallback': "Biyometrik donanım şu anda kullanılamıyor; yedek olarak PİN kodu kullanılacak.",
  'lock_pin_create_title': "Uygulama PİN Kodu Oluştur",
  'lock_pin_create_label': "Yeni PİN Kodu",
  'lock_mode_saved': "Uygulama kilidi modu kaydedildi: {mode}",
  'lock_bio_test_reason': "Family-R biyometrik doğrulama testi",
  'lock_bio_test_ok': "Biyometrik doğrulama başarılı.",
  'lock_bio_test_fail': "Biyometrik doğrulama başarısız veya iptal edildi.",
  'admin_section_title': "Yönetici Kontrol Merkezi",
  'admin_section_desc': "Yönetici PİN kodu (varsayılan 1001) ile zorunlu güncelleme yayınlayın, aile üyelerini / cihazları görüntüleyip uzaktan silin ve tüm gruba duyuru veya alarm gönderin.",
  'admin_open_button': "Yönetici Kontrol Merkezini Aç",
  'safety_section_title': "Küresel Akıllı Güvenlik Araçları",
  'safety_section_desc': "Otomatik kaza / düşme algılama, zamanlayıcılı güvenlik nöbeti (check-in), yerel ağ kamera tarayıcısı, ülkeye göre acil numaralar ve çok dilli acil sağlık kartı.",
  'safety_open_button': "Güvenlik Araçlarını Aç",
  'share_section_title': "Uygulamayı Paylaş / Davet Et",
  'share_section_desc': "Seçili dilde hazır davet mesajını, aile grup kodunuzu ve GitHub APK indirme bağlantısını WhatsApp, E-posta, SMS veya kişilerinizle tek dokunuşla paylaşın.",
  'share_button': "Uygulamayı Paylaş / Davet Et",
  'share_dialog_title': "Uygulamayı Paylaş / Davet Et",
  'share_family_code': "Aile Grup Kodu: {code}",
  'share_invite_preview': "Davet Mesajı Önizlemesi",
  'share_whatsapp': "WhatsApp ile Paylaş",
  'share_email': "E-posta ile Gönder",
  'share_sms': "SMS ile Gönder",
  'share_contacts': "Kişiler / Diğer Uygulamalar",
  'share_qr_button': "QR Kod ile Davet Göster",
  'share_copy': "Davet Metnini Kopyala",
  'share_copied': "Davet metni panoya kopyalandı.",
  'share_code_copied': "Aile grup kodu kopyalandı.",
  'share_qr_title': "QR Kod ile Davet",
  'share_qr_hint': "Bu QR kodu aile üyeniz okutarak uygulamayı indirebilir ve grup koduna katılabilir.",
  'share_action_failed': "Paylaşım açılamadı. Lütfen tekrar deneyin.",
  'share_email_subject': "Family-R Aile Güvenlik Uygulaması Daveti",
  'share_invite_message': "Ailemiz için Family-R güvenlik uygulamasını kullanıyorum. Aile grubumuza katılmak için Aile Grup Kodu: {family_code}\nAndroid APK indir: {apk_link}\nGitHub: {github_link}",
  'share_loading': "Aile grup kodu hazırlanıyor...",
  'language_section_title': "Dil Yönetimi & Yeni Dil Paketi Yükle",
  'language_section_desc': "Yerleşik TR / DE / EN dilleri arasında anında geçiş yapın; Français, Español, Русский veya العربية paketlerini tek tıkla indirip etkinleştirin ya da kendi JSON dil paketinizi yükleyin.",
  'language_current': "Aktif Dil: {language}",
  'language_builtin_title': "Yerleşik Diller (Anında Geçiş)",
  'language_extra_title': "İndirilebilir Ek Dil Paketleri",
  'language_custom_title': "Özel JSON Dil Paketi",
  'language_download': "İndir",
  'language_activate': "Aktif Et",
  'language_active_badge': "Aktif",
  'language_downloading': "İndiriliyor...",
  'language_pack_activated': "{language} dil paketi indirildi ve aktif edildi.",
  'language_download_failed': "Dil paketi indirilemedi.",
  'language_upload_button': "JSON Dil Paketi Yükle",
  'language_import_dialog_title': "JSON Dil Paketi Yükle",
  'language_import_hint': "JSON dosyası seçin veya dil paketi içeriğini buraya yapıştırın. Örnek: {\"code\":\"it\",\"name\":\"Italiano\",\"native_name\":\"Italiano\",\"flag\":\"🇮🇹\",\"strings\":{\"home_title\":\"Registrati\"}}",
  'language_pick_file': "Dosya Seç",
  'language_import_button': "İçe Aktar",
  'language_invalid_json': "Geçersiz dil paketi JSON'u. En az bir 'strings' sözlüğü ve 2-8 harfli bir dil kodu gerekli.",
  'language_imported': "{language} özel dil paketi yüklendi ve aktif edildi.",
  'language_remove': "Kaldır",
  'language_removed': "Dil paketi kaldırıldı.",
  'language_custom_badge': "Özel",
  'language_upload_desc': "Kendi çevirinizi JSON olarak yükleyin; eksik anahtarlar otomatik olarak İngilizce/Türkçe metinlerle tamamlanır.",
  'language_pack_installed': "Kurulu",
  'language_builtin_badge': "Yerleşik",
  'manual_title': "Kullanma Kılavuzu",
  'manual_subtitle': "Family-R'yi güvenli ve eksiksiz kullanmak için 15 bölümlük rehber",
  'manual_section1_title': "1. Zorunlu Telefon Sistem Ayarları",
  'manual_section1_body': "• Ayarlar > Uygulamalar > Family-R > İzinler bölümünden Konum için 'Her zaman izin ver' seçin.\n• Pil ayarlarında Family-R için 'Kısıtlanmamış' / 'Arka planda pil kullanımına izin ver' seçeneğini açın; Samsung cihazlarda 'Uyku modundan hariç tut' ve otomatik başlatmayı etkinleştirin.\n• Kamera, Mikrofon, Bildirimler, Kişiler ve SMS izinlerini verin. Aşağıdaki butonla telefon uygulama ayarlarını doğrudan açabilirsiniz.",
  'manual_section2_title': "2. Aile Grubu & İkinci Telefon Eşleştirme (FAM-2026-R)",
  'manual_section2_body': "• Yönetici telefonda aile grubu oluşturulur; varsayılan davet kodu FAM-2026-R'dir ve güncel kod Genel Ayarlar > Aile Grubu bölümünde görünür.\n• İkinci telefonda Family-R'yi kurun, giriş ekranında aynı Aile Grup Kodunu girin ve DSGVO onayını işaretleyin.\n• İki cihaz aynı grupta göründüğünde konum, kamera, telsiz ve SOS bildirimleri anında paylaşılır.",
  'manual_section3_title': "3. Ev İçi, Ev Kapısı & Araç Kamerası Bağlama",
  'manual_section3_body': "• Ev İçi, Ev Kapısı ve Araba kameraları için RTSP/HTTP/WebRTC adresini ekleyin; örn. rtsp://kullanici:sifre@192.168.1.50:554/stream1.\n• Wi-Fi Ağ Tarayıcı aynı ağdaki RTSP/ONVIF kameraları otomatik bulur; Canlı, Çoklu ve Küresel Yakın Kameralar seçenekleriyle tek kamerayı, aynı anda birçok kamerayı veya konumunuza yakın çevre kameralarını izleyebilirsiniz.\n• Ev kapısı kamerasında çift yönlü ses ve hareket bildirimi, araç kamerasında park/çarpışma kaydı öne çıkar.",
  'manual_section4_title': "4. Laptop / PC & Cep Telefonu Kamerası + Çalınma Koruması",
  'manual_section4_body': "• Laptop / PC kategorisinde webcam yayın linkini (HTTP/RTSP) veya uzaktan erişim adresini kaydedin; cihaz çevrimdışı olursa çalınma takibi başlar.\n• Cep Telefonu kategorisindeki eski/yedek telefonu ön-arka kamera yayını ve konum paylaşımı için kullanabilirsiniz.\n• Çalınma Koruması açıkken uzaktan Alarm, Kilitle/Kayıp ilanı, konum takibi ve ön kamera kanıt fotoğrafı alınabilir; kanıtlar Download/Family-R/ klasörüne kaydedilir.",
  'manual_section5_title': "5. Kapsamlı Kimlik Kartı & Kamera ile Belge Tarama",
  'manual_section5_body': "• Kimlik Kartı ekranında kişiye ait kimlik, ehliyet, pasaport, kan grubu ve acil iletişim bilgilerini düzenli tutun.\n• Kamera ile Belge Tara özelliğiyle belge fotoğrafını çekin; PDF/JPG çıktısı cihazın Download/Family-R/ klasörüne kaydedilir ve güvenli kasada saklanır.\n• Kaydedilen belgeleri gerektiğinde paylaşabilir, silebilir veya yeni belge taraması ekleyebilirsiniz.",
  'manual_section6_title': "6. Bas-Konuş Telsiz, Trafik Kazası Algılama & Güvenlik Nöbeti",
  'manual_section6_body': "• Bas-Konuş Telsiz aynı aile grubundaki telefonlarla anlık sesli telsiz görüşmesi yapar; Wi-Fi veya mobil veri yeterlidir.\n• Trafik Kazası Algılama ivmeölçer ile ani çarpışma/düşme algıladığında geri sayım başlatır ve iptal edilmezse aileye konumlu SOS gönderir.\n• Güvenlik Nöbeti (Check-In Timer) belirlenen süre içinde onay bekler; süre dolarsa otomatik acil durum uyarısı yayınlanır.",
  'manual_section7_title': "7. Uygulama Kilidi, Gizli Tehdit PİN'i, Virüs Kalkanı & Güvenli Çıkış",
  'manual_section7_body': "• Uygulama Kilidi için Hiçbiri, PİN, Parmak İzi / Yüz Tanıma veya PİN + Biyometrik modlarından birini seçin.\n• Gizli Tehdit PİN'i (Duress PIN): Normal PİN'den farklıdır; zor durumda girildiğinde uygulama normal açılır, arka planda aileye sessiz SOS ve canlı GPS gönderilir. 3 hatalı PİN denemesinde ön kamera sessizce fotoğraf çeker.\n• Virüs Kalkanı / Gerçek Zamanlı Güvenlik; root, hata ayıklayıcı ve zararlı bağlantıları izler. Güvenli Çıkış menüsüyle uygulamayı kilitleyip kapatabilir, oturumu silebilirsiniz.",
  'manual_section8_title': "8. Yönetici Kontrol Merkezi & Zorunlu Güncelleme (Force Update) Yayınlama",
  'manual_section8_body': "• Yönetici Kontrol Merkezi'ne yönetici PİN kodu (varsayılan 1453) ile girin; aile üyelerini ve cihazları görüntüleyin, uzaktan silin, duyuru veya toplu alarm gönderin.\n• Zorunlu Güncelleme (Force Update) yayınlarken minimum sürüm numarası, güncelleme notu ve APK indirme bağlantısını girin.\n• Aile üyeleri uygulamayı açtığında sürümleri eskiyse güncelleme ekranı kapanmadan gösterilir ve yeni APK indirilmesi zorunlu olur.",
   'manual_section9_title': "9. Kurulum & İzin Sihirbazı",
   'manual_section9_body': "• Ayarlar > Kurulum & İzin Sihirbazı veya ilk açılışta izin sihirbazı gösterilir; Konum (Her Zaman), Kamera, Mikrofon, Bildirimler, Bluetooth & Yakındaki Cihazlar ve Pil Optimizasyonu izinleri tek ekrandan istenir.\n• Her satırda 'İzin Ver' butonu ile izin istenir, 'İzin Verildi' ile onaylanır; Tüm izinler verilirse 'Kurulumu Tamamla ve Başla' ile uygulama başlar.\n• Pil Optimizasyonu satırında sistem ayarları açma butonu bulunur.",
   'manual_section10_title': "10. Öğretmen Bölümü (Sınıf/Öğrenci/Rapor/Tarama)",
   'manual_section10_body': "• Evrensellik ana ekrandaki 'Öğretmen' butonuyla öğretmen girişi (PIN: 1001) yapılır; öğretmen adı ve şifre güvenli kasada saklanır.\n• Öğretmen Sınıf CRUD, öğrenci ekleme/bırakma, profil fotoğrafı (kamera/Galeri) ve öğrenci kartı (kimlik, sağlık, adres, telefonlar, belge tarama) yönetir.\n• Rapor editörü metin/dosya içe aktarımı, kaydet, kaydet-yeniden, yeni dosya ve yazdırma destekler.",
   'manual_section11_title': "11. Evrensel Yazıcı (Drucker)",
   'manual_section11_body': "• Tüm Android sistem yazıcılarından (Wi-Fi, Bluetooth, USB, Ağ) evrensel yazıcı seçilebilir; PrinterService tüm cihazları tanır.\n• Rapor editörü, öğrenci kartı, polis raporu ve kimlik kartı ekranlarında 'Yazdır (Drucker)' butonu kullanılabilir.",
   'manual_section12_title': "12. Oto GPS/Bluetooth Araç Keşfi",
   'manual_section12_body': "• Ana ekrandaki 'Oto GPS Keşfi' butonu ile çevredeki araç Bluetooth/OBD-II ve BLE GPS etiketleri taranır; sinyal gücü baz alınır.\n• Bulunan araçlar Kaydet & Takip Et ile kaydedilip canlı takip, park konumu ve hız limiti uyarılarıyla yönetilir.",
   'manual_section13_title': "13. Yönetici PİN (1001) & Zorunlu Update",
   'manual_section13_body': "• Yönetici PİN kodu (varsayılan 1001) ile Yönetici Kontrol Merkezi'ye girilir; zorunlu güncelleme yayınlanabilir.\n• Aile üyeleri eski sürümle açarsa güncelleme ekranı gösterilir ve yeni APK indirilmesi zorunlu olur.",
   'manual_section14_title': "14. Şifreli Yedekleme",
   'manual_section14_body': "• Genel Ayarlar > Şifreli Yedekle bölümünden tüm kimlik kartları, kamera linkleri, aile kodu ve ayarlar tek şifreli dosyada kaydedilir.\n• Yedeği Geri Yükle ile güvenli geri yüklenebilir.",
   'manual_section15_title': "15. Acil SOS Widget",
   'manual_section15_body': "• Ana ekrana ACİL SOS Widget'ı eklemek için 'SOS Widget' butonu kullanılır; widget cihazda bir kez eklenirse yeniden eklenebilir.\n• SOS tetiklenirse widget üzerinden anlık acil durum bildirilir.",
   'manual_section16_title': "16. Tüm Harita (Single Map View)",
   'manual_section16_body': "• Ana ekrandaki 'Tüm Harita' butonu tüm kayıtlı kişileri, evleri, arabaları, laptopları ve cep telefonlarını tek OpenStreetMap görünümünde gösterir.\n• Her öğenin renkli ikonu ve pil yüzdesi eş zamanlı gösterilir; 'Yeni Ekle' ile yeni kayıt eklenebilir.\n• Aile üyesi konumu anlık güncellenir ve Supabase'e senkronize edilir.",
   'manual_section17_title': "17. Acil Sağlık Kartı (Emergency Health Card)",
   'manual_section17_body': "• Kimlik & Kart (14) ekranında doğum tarihi, uyruk, engelli durumu, fiziksel ölçümler, sağlık sigortası ve konuşulan diller eklenebilir.\n• 'Acil Sağlık Kartı' tuşuyla çok dilli (TR / DE / EN) tam ekran sağlık kartı açılır ve ambulance/polis araması yapılabilir.\n• Bilgiler Şifreli Yedekleme ile kaydedilir ve Supabase'e yüklenir.",
   'manual_section18_title': "18. Polis Raporu ve Yazdırma",
   'manual_section18_body': "• 'Polis Raporu' ekranı son GPS konumu, pil durumu, seri no/IMEI, kimlik ve kanıt fotoğraflarıyla PDF oluşturur.\n• Rapor /storage/emulated/0/Download/Family-R/ klasörüne kaydedilir ve paylaşılır.\n• Yazdır (Drucker) butonu ile sistem yazıcısına gönderilebilir.",
  'manual_open_settings': "Telefon Uygulama Ayarlarını Aç",
  'manual_settings_open_failed': "Telefon ayarları açılamadı. Lütfen Ayarlar > Uygulamalar > Family-R bölümüne gidin.",
  'shield_card_title': "Ger?ek Zamanl? G?venlik Kalkan?",
  'shield_scanning': "Taran?yor...",
  'shield_last_scan': "Son tarama: {time} ? {status}",
  'shield_secure': "KORUMALI",
  'shield_needs_review': "?NCELEME GEREK?YOR",
  'shield_rescan': "Yeniden Tara",
  'shield_root_title': "Root / su ?kili Kontrol?",
  'shield_root_ok': "Root / su ikilisi bulunmad?",
  'shield_root_found': "??pheli root ikilileri: {items}",
  'shield_debug_title': "Hata Ay?klama ?zleri",
  'shield_debug_ok': "Hata ay?klay?c? ba?l? de?il",
  'shield_debug_found': "Hata ay?klay?c? ba?l? (TracerPid / Debugger)",
  'shield_build_title': "G?venli Derleme",
  'shield_build_ok': "Release / g?venli derleme",
  'shield_build_debug': "Hata ay?klanabilir / debug derleme tespit edildi",
  'shield_link_title': "Zararl? Y?nlendirme Filtresi",
  'shield_link_ok': "javascript: ve file:// y?nlendirmeleri engellendi",
  'shield_link_blocked': "{count} zararl? y?nlendirme engellendi ? Son: {last}",
  'lock_screen_title': "Family-R G?venli Giri?",
  'lock_screen_pin_label': "P?N Kodu",
  'lock_screen_pin_open': "P?N ile A?",
  'lock_screen_bio_open': "Parmak ?zi / Y?z Tan?ma ile A?",
  'lock_screen_err_bio_bio': "Biyometrik do?rulama ba?ar?s?z. Tekrar deneyin.",
  'lock_screen_err_bio_pin': "Biyometrik do?rulama ba?ar?s?z. P?N kodunuzu girebilirsiniz.",
  'lock_screen_err_pin': "Hatal? P?N kodu. L?tfen tekrar deneyin.",
  'auto_gps_button': "Oto GPS Keşfi",
  'auto_gps_title': "Oto GPS & Araç Takip Merkezi",
  'auto_gps_radar_section': "1. Çevredeki Araç Bluetooth / OBD-II & GPS Etiketleri Radarı",
  'auto_gps_radar_desc': "Yakındaki araç sistemlerini, OBD-II modüllerini ve BLE GPS takip cihazlarını sinyal gücüyle tarayın; tek dokunuşla Araba veya Kişi olarak kaydedip takibe alın.",
  'auto_gps_scan_start': "Taramayı Başlat",
  'auto_gps_scan_stop': "Taramayı Durdur",
  'auto_gps_scanning': "Taranıyor...",
  'auto_gps_no_devices': "Henüz cihaz bulunamadı. Taramayı başlatın.",
  'auto_gps_save_track': "Kaydet & Takip Et",
  'auto_gps_saved_badge': "Kayıtlı",
  'auto_gps_saved': "{name} kaydedildi ve canlı takibe alındı.",
  'auto_gps_already_saved': "Bu cihaz zaten kayıtlı listede.",
  'auto_gps_signal': "Sinyal: {rssi} dBm",
  'auto_gps_kind_obd': "OBD-II Araç Modülü",
  'auto_gps_kind_car': "Araç Sistemi / Dashcam",
  'auto_gps_kind_gps': "BLE GPS Takip Cihazı",
  'auto_gps_kind_unknown': "BLE Etiket / Takip Cihazı",
  'auto_gps_bt_off': "Bluetooth kapalı veya gerekli izinler verilmedi.",
  'auto_gps_bt_unsupported': "Bu cihaz Bluetooth LE taramasını desteklemiyor.",
  'auto_gps_bt_error': "Bluetooth taraması başlatılamadı: {error}",
  'auto_gps_cloud_section': "2. Aile Bulut GPS Cihazları Otomatik Keşfi",
  'auto_gps_cloud_desc': "Aynı aile koduna bağlı Supabase family_items kayıtlarını tarar; yerel listede olmayan telefon ve araçları tek tıkla ekler.",
  'auto_gps_cloud_refresh': "Yenile",
  'auto_gps_cloud_loading': "Bulut taranıyor...",
  'auto_gps_cloud_empty': "Yeni bulut cihazı bulunamadı.",
  'auto_gps_cloud_add': "Listeye Ekle",
  'auto_gps_cloud_added': "{name} listeye eklendi.",
  'auto_gps_cloud_requires_login': "Bulut keşfi için Supabase oturumu gerekli.",
  'auto_gps_settings_section': "3. Otomatik GPS & Akıllı Park Ayarları",
  'auto_gps_auto_park': "Arabadan inince otomatik park konumu kaydet",
  'auto_gps_auto_park_desc': "Araç durduğunda son GPS konumu kayıtlı araca park yeri olarak işlenir.",
  'auto_gps_directions': "Arabama Yol Tarifi",
  'auto_gps_no_car': "Listede kayıtlı araba bulunamadı.",
  'auto_gps_directions_failed': "Yol tarifi açılamadı.",
  'auto_gps_interval_title': "Canlı GPS güncelleme sıklığı",
  'auto_gps_interval_5': "5 sn",
  'auto_gps_interval_15': "15 sn",
  'auto_gps_interval_60': "60 sn",
  'auto_gps_speed_limit': "Maksimum hız limiti uyarısı",
  'auto_gps_speed_limit_value': "Limit: {speed} km/s",
  'auto_gps_auto_save': "Yeni algılanan GPS'leri otomatik kaydet",
  'auto_gps_live_title': "Canlı Takip",
  'auto_gps_live_waiting': "GPS konumu bekleniyor...",
  'auto_gps_live_pos': "Konum: {lat}, {lng}",
  'auto_gps_live_speed': "Hız: {speed} km/s",
  'auto_gps_speed_warning': "Hız limiti aşıldı: {speed} km/s",
  'auto_gps_settings_saved': "Ayarlar kaydedildi.",
  'auto_gps_park_saved': "Park konumu kaydedildi: {name}",
  'auto_gps_auto_added': "Otomatik kaydedildi: {name}",
  'auto_gps_permission_needed': "Canlı GPS için konum izni verin.",
  'auto_gps_ble_id': "Bluetooth Kimliği",
};

const Map<String, String> kDeStrings = {
  'app_tagline': "Sicherheitszentrale für Familie, Zuhause, Tür & unterwegs",
  'login_title': "Familienkonto-Anmeldung",
  'login_phone_label': "Ihre Telefonnummer (optional)",
  'login_code_label': "Familiengruppen-Code",
  'login_gdpr': "Ich stimme den DSGVO- / Einwilligungs- und Standortfreigabebedingungen zu",
  'login_button': "Jetzt anmelden",
  'home_title': "Registrierte Geräte",
  'tooltip_safety_tools': "Globale Sicherheitswerkzeuge",
  'tooltip_admin_center': "Admin-Kontrollzentrum",
  'tooltip_general_settings': "Allgemeine Einstellungen",
  'tooltip_share_app': "App teilen / Einladen",
  'tooltip_user_manual': "Benutzerhandbuch",
  'tooltip_more': "Mehr",
  'exit_lock_button': "Beenden / Sperren",
  'fab_add': "Hinzufügen",
  'filter_all': "Alle",
  'cat_kisi': "Personen",
  'cat_evIci': "Innenbereich",
  'default_ev_ici_camera_name': "Innenkamera",
  'cat_evKapisi': "Haustür",
  'cat_araba': "Auto",
  'cat_laptopPc': "Laptop / PC",
  'cat_cepTelefonu': "Mobiltelefon",
  'item_menu_14': "14 Menüs",
  'item_menu_14_protect': "14 Menüs + Schutz",
  'item_battery': "Akku: %{battery}",
  'exit_dialog_title': "Beenden / Sperren",
  'exit_lock_close_title': "Sperren und Schließen",
  'exit_lock_close_sub': "Sperrt die App und beendet sie mit SystemNavigator.pop().",
  'exit_logout_title': "Abmelden und Sperren",
  'exit_logout_sub': "Beendet die Familiensitzung und kehrt zum Anmeldebildschirm zurück.",
  'exit_reset_title': "Sitzungsdaten zurücksetzen",
  'exit_reset_sub': "Meldet ab und löscht lokale Daten sowie Sperreinstellungen.",
  'generic_ok': "OK",
  'generic_cancel': "Abbrechen",
  'generic_save': "Speichern",
  'generic_close': "Schließen",
  'alarm_stop': "Alarm stoppen",
  'alarm_stop_close': "Alarm stoppen / Schließen",
  'incoming_duress_title': "Notfall / Stiller Hilferuf (DURESS)",
  'incoming_alarm_title': "Admin-Sammelalarm",
  'incoming_broadcast_title': "Admin-Ankündigung",
  'incoming_sos_title': "Notruf SOS: {sender}",
  'incoming_sos_empty': "Notfallmeldung erhalten.",
  'incoming_duress_body': "{sender} hat ein stilles Hilfssignal gesendet!\n{detail}\n{location}",
  'incoming_duress_sos_priority': "Hochpriorisierter SOS-Anruf eingegangen.",
  'incoming_duress_gps_label': "Live-GPS-Aktualisierung:",
  'incoming_location': "Standort: {coords}",
  'incoming_no_location': "Standort konnte nicht ermittelt werden.",
  'device_alarm_title': "🚨 GERÄTEALARM",
  'device_alarm_default': "Lauter Fernalarm ist aktiv!",
  'device_lock_title': "🔒 GERÄT GESPERRT / VERLOREN",
  'device_lock_default': "Dieses Gerät wurde als verloren gemeldet. Bitte kontaktieren Sie die Familie des Finders.",
  'device_unlock_button': "Entsperren",
  'add_dialog_title': "Neue Person / Haus / Tür / Auto / Laptop / Telefon hinzufügen",
  'add_category_label': "Kategorie wählen",
  'add_cat_kisi': "Personen (Person / Familienmitglied)",
  'add_cat_evIci': "Innenraum- / Arbeitsplatzkamera",
  'add_cat_evKapisi': "Haustürkamera",
  'add_cat_araba': "Auto- / Dashcam-Kamera",
  'add_cat_laptopPc': "Laptop / PC (Fernkamera + Diebstahlschutz)",
  'add_cat_cepTelefonu': "Mobiltelefon (Fernkamera + Diebstahlschutz)",
  'add_name_label': "Name (z. B. Wohnzimmerkamera, Auto 2)",
  'add_location_label': "Standort / Beschreibung",
  'add_camera_label': "Kamera-RTSP/HTTP/WebRTC-Link oder Telefonnummer",
  'add_default_subtitle': "Registriertes Gerät",
  'add_default_status': "Aktiv",
  'settings_title': "Allgemeine App-Einstellungen",
  'settings_group_title': "1. Familiengruppe & Rollen",
  'settings_group_line': "Admin: +49 170 0000000 • Einladungscode: {code}",
  'settings_gps_title': "2. GPS- & Akku-Optimierung",
  'gps_5': "5 Sekunden (Live-Verfolgung)",
  'gps_30': "30 Sekunden (Ausgewogen)",
  'gps_120': "2 Minuten (Energiesparen)",
  'settings_sos': "3. SOS-Alarm, der den Lautlosmodus durchbricht",
  'settings_camera': "4. Kamera & Netzwerk (RTSP / ONVIF / WireGuard)",
  'settings_camera_sub': "Fernzugriffstunnel und Hardwarebeschleunigung aktiv",
  'settings_travel': "5. Berechtigungs- & Reiseautomatisierung",
  'settings_ghost': "6. DSGVO-Zeitlicher Datenschutz- / Pausenmodus",
  'settings_cache': "7. Offline-Cache & verschlüsselter Tresor",
  'settings_cache_sub': "Flutter Secure Storage aktiv",
  'lock_section_title': "App-Sperre & biometrische Sicherheit",
  'lock_bio_available': "Biometrische Hardware (Fingerabdruck / Gesichtserkennung) ist verfügbar.",
  'lock_bio_unavailable': "Biometrische Hardware ist auf diesem Gerät nicht verfügbar oder nicht eingerichtet.",
  'lock_active_mode': "Aktiver Modus: {mode}",
  'lock_pin_status': "PIN-Code: {pin} • Geheime Hilfs-PIN: {duress}",
  'lock_pin_not_set': "Nicht festgelegt",
  'lock_pin_set': "Festgelegt ({digits} Ziffern)",
  'lock_duress_off': "Aus",
  'lock_duress_on': "Aktiv",
  'lock_info_text': "Nach 3 fehlerhaften PIN-Eingaben nimmt die Frontkamera still ein Foto auf und speichert es unter /storage/emulated/0/Download/Family-R/. Bei Eingabe der geheimen Hilfs-PIN öffnet sich die App normal, während im Hintergrund ein SOS mit hoher Priorität und Live-GPS an die Familie gesendet wird.",
  'lock_set_pin': "PIN-Code festlegen",
  'lock_change_pin': "PIN-Code ändern",
  'lock_set_duress': "Geheime Hilfs-PIN festlegen",
  'lock_change_duress': "Geheime Hilfs-PIN ändern / entfernen",
  'lock_test_bio': "Biometrie testen",
  'lock_mode_none': "Keine (Direktzugriff – Standard)",
  'lock_mode_pin': "Anmeldung mit PIN-Code",
  'lock_mode_bio': "Fingerabdruck / Gesichtserkennung (biometrisch)",
  'lock_mode_pin_bio': "PIN + Biometrie kombiniert",
  'lock_short_none': "Ungesperrt",
  'lock_short_pin': "PIN-Code",
  'lock_short_bio': "Biometrie",
  'lock_short_pin_bio': "PIN + Biometrie",
  'lock_pin_dialog_title': "App-PIN-Code festlegen / ändern",
  'lock_pin_label': "App-PIN-Code",
  'lock_pin_helper': "Leer lassen zum Entfernen (4–8 Ziffern)",
  'lock_pin_rule': "4–8-stellige Zahl",
  'lock_pin_confirm_label': "{label} (Wiederholung)",
  'lock_pin_err_format': "Die PIN muss eine 4–8-stellige Zahl sein.",
  'lock_pin_err_match': "Die PIN-Codes stimmen nicht überein.",
  'lock_pin_err_same_duress': "Die geheime Hilfs-PIN darf nicht mit der normalen PIN identisch sein.",
  'lock_pin_saved': "App-PIN-Code gespeichert.",
  'lock_duress_dialog_title': "Geheime Hilfs-PIN (Duress)",
  'lock_duress_label': "Geheime Hilfs-PIN",
  'lock_duress_removed': "Geheime Hilfs-PIN entfernt.",
  'lock_duress_saved': "Geheime Hilfs-PIN gespeichert. Bei Eingabe öffnet sich die App und sendet still SOS + Live-GPS an die Familie.",
  'lock_bio_unavailable_mode': "Biometrische Prüfung ist auf diesem Gerät nicht verfügbar. Wählen Sie PIN oder PIN + Biometrie.",
  'lock_bio_fallback': "Biometrische Hardware ist derzeit nicht verfügbar; die PIN wird als Ersatz verwendet.",
  'lock_pin_create_title': "App-PIN-Code erstellen",
  'lock_pin_create_label': "Neuer PIN-Code",
  'lock_mode_saved': "App-Sperrmodus gespeichert: {mode}",
  'lock_bio_test_reason': "Family-R Biometrie-Test",
  'lock_bio_test_ok': "Biometrische Prüfung erfolgreich.",
  'lock_bio_test_fail': "Biometrische Prüfung fehlgeschlagen oder abgebrochen.",
  'admin_section_title': "Admin-Kontrollzentrum",
  'admin_section_desc': "Mit dem Admin-PIN-Code (Standard 1001) Pflicht-Updates veröffentlichen, Familienmitglieder / Geräte anzeigen und remote löschen sowie Ankündigungen oder Alarm an die ganze Gruppe senden.",
  'admin_open_button': "Admin-Kontrollzentrum öffnen",
  'safety_section_title': "Globale intelligente Sicherheitswerkzeuge",
  'safety_section_desc': "Automatische Unfall- / Sturzerkennung, zeitgesteuerte Sicherheitswache (Check-In), lokaler Netzwerk-Kamerasuchlauf, länderspezifische Notrufnummern und mehrsprachige Notfall-Gesundheitskarte.",
  'safety_open_button': "Sicherheitswerkzeuge öffnen",
  'share_section_title': "App teilen / Einladen",
  'share_section_desc': "Teilen Sie die fertige Einladung in der gewählten Sprache, Ihren Familiengruppen-Code und den GitHub-APK-Downloadlink mit einem Tipp per WhatsApp, E-Mail, SMS oder mit Ihren Kontakten.",
  'share_button': "App teilen / Einladen",
  'share_dialog_title': "App teilen / Einladen",
  'share_family_code': "Familiengruppen-Code: {code}",
  'share_invite_preview': "Vorschau der Einladungsnachricht",
  'share_whatsapp': "Per WhatsApp teilen",
  'share_email': "Per E-Mail senden",
  'share_sms': "Per SMS senden",
  'share_contacts': "Kontakte / Andere Apps",
  'share_qr_button': "Einladung als QR-Code zeigen",
  'share_copy': "Einladungstext kopieren",
  'share_copied': "Einladungstext in die Zwischenablage kopiert.",
  'share_code_copied': "Familiengruppen-Code kopiert.",
  'share_qr_title': "Einladung per QR-Code",
  'share_qr_hint': "Ihr Familienmitglied kann diesen QR-Code scannen, um die App herunterzuladen und dem Gruppen-Code beizutreten.",
  'share_action_failed': "Teilen konnte nicht geöffnet werden. Bitte erneut versuchen.",
  'share_email_subject': "Family-R Einladung zur Familien-Sicherheits-App",
  'share_invite_message': "Ich nutze die Family-R Sicherheits-App für unsere Familie. Familiengruppen-Code zum Beitreten: {family_code}\nAndroid-APK herunterladen: {apk_link}\nGitHub: {github_link}",
  'share_loading': "Familiengruppen-Code wird vorbereitet...",
  'language_section_title': "Sprachverwaltung & neues Sprachpaket laden",
  'language_section_desc': "Wechseln Sie sofort zwischen den integrierten Sprachen TR / DE / EN; laden und aktivieren Sie Français, Español, Русский oder العربية mit einem Tipp oder laden Sie Ihr eigenes JSON-Sprachpaket hoch.",
  'language_current': "Aktive Sprache: {language}",
  'language_builtin_title': "Integrierte Sprachen (sofortiger Wechsel)",
  'language_extra_title': "Herunterladbare Zusatzpakete",
  'language_custom_title': "Eigenes JSON-Sprachpaket",
  'language_download': "Herunterladen",
  'language_activate': "Aktivieren",
  'language_active_badge': "Aktiv",
  'language_downloading': "Wird heruntergeladen...",
  'language_pack_activated': "Sprachpaket {language} heruntergeladen und aktiviert.",
  'language_download_failed': "Sprachpaket konnte nicht heruntergeladen werden.",
  'language_upload_button': "JSON-Sprachpaket hochladen",
  'language_import_dialog_title': "JSON-Sprachpaket hochladen",
  'language_import_hint': "Wählen Sie eine JSON-Datei oder fügen Sie den Inhalt hier ein. Beispiel: {\"code\":\"it\",\"name\":\"Italiano\",\"native_name\":\"Italiano\",\"flag\":\"🇮🇹\",\"strings\":{\"home_title\":\"Registrati\"}}",
  'language_pick_file': "Datei wählen",
  'language_import_button': "Importieren",
  'language_invalid_json': "Ungültiges Sprachpaket-JSON. Mindestens ein 'strings'-Objekt und ein 2–8-stelliger Sprachcode sind erforderlich.",
  'language_imported': "Eigenes Sprachpaket {language} hochgeladen und aktiviert.",
  'language_remove': "Entfernen",
  'language_removed': "Sprachpaket entfernt.",
  'language_custom_badge': "Benutzerdefiniert",
  'language_upload_desc': "Laden Sie Ihre eigene Übersetzung als JSON hoch; fehlende Schlüssel werden automatisch mit englischen/türkischen Texten ergänzt.",
  'language_pack_installed': "Installiert",
  'language_builtin_badge': "Integriert",
  'manual_title': "Benutzerhandbuch",
  'manual_subtitle': "15-teiliger Leitfaden für die sichere und vollständige Nutzung von Family-R",
  'manual_section1_title': "1. Erforderliche Telefon-Systemeinstellungen",
  'manual_section1_body': "• Wählen Sie unter Einstellungen > Apps > Family-R > Berechtigungen für Standort 'Immer zulassen'.\n• Aktivieren Sie in den Akkueinstellungen für Family-R 'Nicht eingeschränkt' / 'Akku im Hintergrund zulassen'; aktivieren Sie bei Samsung-Geräten 'Aus Ruhezustand ausschließen' und den Autostart.\n• Erteilen Sie Berechtigungen für Kamera, Mikrofon, Benachrichtigungen, Kontakte und SMS. Über die Schaltfläche unten öffnen Sie die App-Einstellungen direkt.",
  'manual_section2_title': "2. Familiengruppe & zweites Telefon koppeln (FAM-2026-R)",
  'manual_section2_body': "• Die Familiengruppe wird auf dem Admin-Telefon erstellt; der Standard-Einladungscode ist FAM-2026-R und der aktuelle Code wird unter Allgemeine Einstellungen > Familiengruppe angezeigt.\n• Installieren Sie Family-R auf dem zweiten Telefon, geben Sie auf dem Anmeldebildschirm denselben Familiengruppen-Code ein und bestätigen Sie die DSGVO-Zustimmung.\n• Sobald beide Geräte in derselben Gruppe erscheinen, werden Standort, Kamera, Funkgerät und SOS-Benachrichtigungen sofort geteilt.",
  'manual_section3_title': "3. Innen-, Haustür- & Autokamera verbinden",
  'manual_section3_body': "• Fügen Sie für Innen-, Haustür- und Autokameras die RTSP/HTTP/WebRTC-Adresse hinzu, z. B. rtsp://benutzer:passwort@192.168.1.50:554/stream1.\n• Der WLAN-Netzwerkscanner findet RTSP/ONVIF-Kameras im selben Netzwerk automatisch; mit Live-, Mehrfach- und globalen Nahkameras können Sie eine Kamera, mehrere gleichzeitig oder Umgebungskameras in Ihrer Nähe ansehen.\n• Bei der Haustürkamera stehen Zwei-Wege-Audio und Bewegungsmeldung, bei der Autokamera Park-/Kollisionsaufzeichnung im Vordergrund.",
  'manual_section4_title': "4. Laptop / PC- & Mobiltelefonkamera + Diebstahlschutz",
  'manual_section4_body': "• Speichern Sie in der Kategorie Laptop / PC den Webcam-Streamlink (HTTP/RTSP) oder die Fernzugriffsadresse; wird das Gerät offline, beginnt die Diebstahlverfolgung.\n• Ein altes / Ersatztelefon in der Kategorie Mobiltelefon kann für Front-/Rückkamera-Stream und Standortfreigabe genutzt werden.\n• Bei aktivem Diebstahlschutz sind Fernalarm, Sperren/Verlustmeldung, Standortverfolgung und ein Frontkamera-Beweisfoto möglich; Beweise werden im Ordner Download/Family-R/ gespeichert.",
  'manual_section5_title': "5. Umfassender Ausweis & Dokumentenscan per Kamera",
  'manual_section5_body': "• Halten Sie im Ausweis-Bildschirm Ausweis, Führerschein, Reisepass, Blutgruppe und Notfallkontakte der Person aktuell.\n• Fotografieren Sie Dokumente mit der Funktion 'Dokument scannen'; die PDF/JPG-Ausgabe wird im Ordner Download/Family-R/ des Geräts gespeichert und im sicheren Tresor abgelegt.\n• Gespeicherte Dokumente können Sie bei Bedarf teilen, löschen oder neue Scans hinzufügen.",
  'manual_section6_title': "6. Push-to-Talk-Funkgerät, Unfallerkennung & Sicherheitswache",
  'manual_section6_body': "• Das Push-to-Talk-Funkgerät ermöglicht sofortige Sprachkommunikation mit Telefonen derselben Familiengruppe; WLAN oder mobile Daten genügen.\n• Die Verkehrsunfallerkennung startet bei plötzlichem Aufprall/Sturz über den Beschleunigungssensor einen Countdown und sendet bei Nichtabbruch einen SOS mit Standort an die Familie.\n• Die Sicherheitswache (Check-In-Timer) erwartet innerhalb der festgelegten Zeit eine Bestätigung; läuft die Zeit ab, wird automatisch ein Notfallhinweis ausgelöst.",
  'manual_section7_title': "7. App-Sperre, geheime Bedrohungs-PIN, Virenschutz & sicheres Beenden",
  'manual_section7_body': "• Wählen Sie für die App-Sperre Keine, PIN, Fingerabdruck / Gesichtserkennung oder PIN + Biometrie.\n• Geheime Bedrohungs-PIN (Duress PIN): Sie unterscheidet sich von der normalen PIN; bei Eingabe in einer Gefahr öffnet sich die App normal und sendet im Hintergrund still SOS und Live-GPS an die Familie. Nach 3 falschen PIN-Eingaben nimmt die Frontkamera still ein Foto auf.\n• Virenschutz / Echtzeitsicherheit überwacht Root, Debugger und gefährliche Links. Über das sichere Beenden-Menü können Sie die App sperren und schließen oder die Sitzung löschen.",
  'manual_section8_title': "8. Admin-Kontrollzentrum & Pflicht-Update (Force Update) veröffentlichen",
  'manual_section8_body': "• Melden Sie sich mit dem Admin-PIN-Code (Standard 1453) im Admin-Kontrollzentrum an; zeigen Sie Familienmitglieder und Geräte an, löschen Sie remote und senden Sie Ankündigungen oder Sammelalarm.\n• Geben Sie beim Veröffentlichen eines Pflicht-Updates (Force Update) Mindestversion, Update-Hinweis und APK-Downloadlink ein.\n• Öffnen Familienmitglieder die App mit einer älteren Version, erscheint der Update-Bildschirm ohne Schließenmöglichkeit und der Download der neuen APK ist verpflichtend.",
   'manual_section9_title': "9. Kurulum & İzin Sihirbazı",
   'manual_section9_body': "• Ayarlar > Kurulum & İzin Sihirbazı veya ilk açılışta izin sihirbazı gösterilir; Konum (Her Zaman), Kamera, Mikrofon, Bildirimler, Bluetooth & Yakındaki Cihazlar ve Pil Optimizasyonu izinleri tek ekrandan istenir.\n• Her satırda 'İzin Ver' butonu ile izin istenir, 'İzin Verildi' ile onaylanır; Tüm izinler verilirse 'Kurulumu Tamamla ve Başla' ile uygulama başlar.\n• Pil Optimizasyonu satırında sistem ayarları açma butonu bulunur.",
   'manual_section10_title': "10. Öğretmen Bölümü (Sınıf/Öğrenci/Rapor/Tarama)",
   'manual_section10_body': "• Evrensellik ana ekrandaki 'Öğretmen' butonuyla öğretmen girişi (PIN: 1001) yapılır; öğretmen adı ve şifre güvenli kasada saklanır.\n• Öğretmen Sınıf CRUD, öğrenci ekleme/bırakma, profil fotoğrafı (kamera/Galeri) ve öğrenci kartı (kimlik, sağlık, adres, telefonlar, belge tarama) yönetir.\n• Rapor editörü metin/dosya içe aktarımı, kaydet, kaydet-yeniden, yeni dosya ve yazdırma destekler.",
   'manual_section11_title': "11. Evrensel Yazıcı (Drucker)",
   'manual_section11_body': "• Tüm Android sistem yazıcılarından (Wi-Fi, Bluetooth, USB, Ağ) evrensel yazıcı seçilebilir; PrinterService tüm cihazları tanır.\n• Rapor editörü, öğrenci kartı, polis raporu ve kimlik kartı ekranlarında 'Yazdır (Drucker)' butonu kullanılabilir.",
   'manual_section12_title': "12. Oto GPS/Bluetooth Araç Keşfi",
   'manual_section12_body': "• Ana ekrandaki 'Oto GPS Keşfi' butonu ile çevredeki araç Bluetooth/OBD-II ve BLE GPS etiketleri taranır; sinyal gücü baz alınır.\n• Bulunan araçlar Kaydet & Takip Et ile kaydedilip canlı takip, park konumu ve hız limiti uyarılarıyla yönetilir.",
   'manual_section13_title': "13. Yönetici PİN (1001) & Zorunlu Update",
   'manual_section13_body': "• Yönetici PİN kodu (varsayılan 1001) ile Yönetici Kontrol Merkezi'ye girilir; zorunlu güncelleme yayınlanabilir.\n• Aile üyeleri eski sürümle açarsa güncelleme ekranı gösterilir ve yeni APK indirilmesi zorunlu olur.",
   'manual_section14_title': "14. Şifreli Yedekleme",
   'manual_section14_body': "• Genel Ayarlar > Şifreli Yedekle bölümünden tüm kimlik kartları, kamera linkleri, aile kodu ve ayarlar tek şifreli dosyada kaydedilir.\n• Yedeği Geri Yükle ile güvenli geri yüklenebilir.",
   'manual_section15_title': "15. Acil SOS Widget",
   'manual_section15_body': "• Ana ekrana ACİL SOS Widget'ı eklemek için 'SOS Widget' butonu kullanılır; widget cihazda bir kez eklenirse yeniden eklenebilir.\n• SOS tetiklenirse widget üzerinden anlık acil durum bildirilir.",
   'manual_section16_title': "16. Tüm Harita (Single Map View)",
   'manual_section16_body': "• Ana ekrandaki 'Tüm Harita' butonu tüm kayıtlı kişileri, evleri, arabaları, laptopları ve cep telefonlarını tek OpenStreetMap görünümünde gösterir.\n• Her öğenin renkli ikonu ve pil yüzdesi eş zamanlı gösterilir; 'Yeni Ekle' ile yeni kayıt eklenebilir.\n• Aile üyesi konumu anlık güncellenir ve Supabase'e senkronize edilir.",
   'manual_section17_title': "17. Acil Sağlık Kartı (Emergency Health Card)",
   'manual_section17_body': "• Kimlik & Kart (14) ekranında doğum tarihi, uyruk, engelli durumu, fiziksel ölçümler, sağlık sigortası ve konuşulan diller eklenebilir.\n• 'Acil Sağlık Kartı' tuşuyla çok dilli (TR / DE / EN) tam ekran sağlık kartı açılır ve ambulance/polis araması yapılabilir.\n• Bilgiler Şifreli Yedekleme ile kaydedilir ve Supabase'e yüklenir.",
   'manual_section18_title': "18. Polis Raporu ve Yazdırma",
   'manual_section18_body': "• 'Polis Raporu' ekranı son GPS konumu, pil durumu, seri no/IMEI, kimlik ve kanıt fotoğraflarıyla PDF oluşturur.\n• Rapor /storage/emulated/0/Download/Family-R/ klasörüne kaydedilir ve paylaşılır.\n• Yazdır (Drucker) butonu ile sistem yazıcısına gönderilebilir.",
  'manual_open_settings': "Telefon-App-Einstellungen öffnen",
  'manual_settings_open_failed': "Telefoneinstellungen konnten nicht geöffnet werden. Bitte gehen Sie zu Einstellungen > Apps > Family-R.",
  'shield_card_title': "Echtzeit-Sicherheitsschild",
  'shield_scanning': "Wird gescannt...",
  'shield_last_scan': "Letzter Scan: {time} ? {status}",
  'shield_secure': "GESCH?TZT",
  'shield_needs_review': "?BERPR?FUNG ERFORDERLICH",
  'shield_rescan': "Erneut scannen",
  'shield_root_title': "Root-/su-Bin?rpr?fung",
  'shield_root_ok': "Keine Root-/su-Bin?rdatei gefunden",
  'shield_root_found': "Verd?chtige Root-Bin?rdateien: {items}",
  'shield_debug_title': "Debug-Spuren",
  'shield_debug_ok': "Kein Debugger verbunden",
  'shield_debug_found': "Debugger verbunden (TracerPid / Debugger)",
  'shield_build_title': "Sicherer Build",
  'shield_build_ok': "Release / sicherer Build",
  'shield_build_debug': "Debugf?higer / Debug-Build erkannt",
  'shield_link_title': "Filter f?r sch?dliche Weiterleitungen",
  'shield_link_ok': "javascript:- und file://-Weiterleitungen blockiert",
  'shield_link_blocked': "{count} sch?dliche Weiterleitungen blockiert ? Letzte: {last}",
  'lock_screen_title': "Family-R Sichere Anmeldung",
  'lock_screen_pin_label': "PIN-Code",
  'lock_screen_pin_open': "Mit PIN ?ffnen",
  'lock_screen_bio_open': "Mit Fingerabdruck / Gesichtserkennung ?ffnen",
  'lock_screen_err_bio_bio': "Biometrische Pr?fung fehlgeschlagen. Erneut versuchen.",
  'lock_screen_err_bio_pin': "Biometrische Pr?fung fehlgeschlagen. Sie k?nnen Ihre PIN eingeben.",
  'lock_screen_err_pin': "Falscher PIN-Code. Bitte erneut versuchen.",
  'auto_gps_button': "Auto-GPS-Erkennung",
  'auto_gps_title': "Auto-GPS- & Fahrzeug-Tracking-Zentrale",
  'auto_gps_radar_section': "1. Radar für Fahrzeug-Bluetooth / OBD-II & GPS-Tags in der Nähe",
  'auto_gps_radar_desc': "Fahrzeugsysteme, OBD-II-Module und BLE-GPS-Tracker in der Nähe mit Signalstärke scannen und mit einem Tipp als Auto oder Person speichern und verfolgen.",
  'auto_gps_scan_start': "Scan starten",
  'auto_gps_scan_stop': "Scan stoppen",
  'auto_gps_scanning': "Wird gescannt...",
  'auto_gps_no_devices': "Noch keine Geräte gefunden. Starten Sie den Scan.",
  'auto_gps_save_track': "Speichern & Verfolgen",
  'auto_gps_saved_badge': "Gespeichert",
  'auto_gps_saved': "{name} gespeichert und in die Live-Verfolgung aufgenommen.",
  'auto_gps_already_saved': "Dieses Gerät ist bereits in der Liste.",
  'auto_gps_signal': "Signal: {rssi} dBm",
  'auto_gps_kind_obd': "OBD-II-Fahrzeugmodul",
  'auto_gps_kind_car': "Fahrzeugsystem / Dashcam",
  'auto_gps_kind_gps': "BLE-GPS-Tracker",
  'auto_gps_kind_unknown': "BLE-Tag / Tracker",
  'auto_gps_bt_off': "Bluetooth ist aus oder Berechtigungen wurden nicht erteilt.",
  'auto_gps_bt_unsupported': "Dieses Gerät unterstützt kein Bluetooth-LE-Scanning.",
  'auto_gps_bt_error': "Bluetooth-Scan konnte nicht gestartet werden: {error}",
  'auto_gps_cloud_section': "2. Automatische Erkennung von Familien-Cloud-GPS-Geräten",
  'auto_gps_cloud_desc': "Scannt Supabase-family_items-Einträge mit demselben Familiencode und fügt fehlende Telefone und Fahrzeuge mit einem Tipp zur lokalen Liste hinzu.",
  'auto_gps_cloud_refresh': "Aktualisieren",
  'auto_gps_cloud_loading': "Cloud wird gescannt...",
  'auto_gps_cloud_empty': "Keine neuen Cloud-Geräte gefunden.",
  'auto_gps_cloud_add': "Zur Liste hinzufügen",
  'auto_gps_cloud_added': "{name} zur Liste hinzugefügt.",
  'auto_gps_cloud_requires_login': "Für die Cloud-Erkennung ist eine Supabase-Sitzung erforderlich.",
  'auto_gps_settings_section': "3. Automatische GPS- & intelligente Parkeinstellungen",
  'auto_gps_auto_park': "Parkposition beim Aussteigen automatisch speichern",
  'auto_gps_auto_park_desc': "Wenn das Fahrzeug steht, wird die letzte GPS-Position als Parkplatz des registrierten Autos gespeichert.",
  'auto_gps_directions': "Route zu meinem Auto",
  'auto_gps_no_car': "Kein registriertes Auto in der Liste gefunden.",
  'auto_gps_directions_failed': "Route konnte nicht geöffnet werden.",
  'auto_gps_interval_title': "Live-GPS-Aktualisierungsintervall",
  'auto_gps_interval_5': "5 Sek.",
  'auto_gps_interval_15': "15 Sek.",
  'auto_gps_interval_60': "60 Sek.",
  'auto_gps_speed_limit': "Warnung bei maximaler Geschwindigkeitsbegrenzung",
  'auto_gps_speed_limit_value': "Limit: {speed} km/h",
  'auto_gps_auto_save': "Neu erkannte GPS-Geräte automatisch speichern",
  'auto_gps_live_title': "Live-Verfolgung",
  'auto_gps_live_waiting': "Warte auf GPS-Position...",
  'auto_gps_live_pos': "Position: {lat}, {lng}",
  'auto_gps_live_speed': "Geschwindigkeit: {speed} km/h",
  'auto_gps_speed_warning': "Geschwindigkeitslimit überschritten: {speed} km/h",
  'auto_gps_settings_saved': "Einstellungen gespeichert.",
  'auto_gps_park_saved': "Parkposition gespeichert: {name}",
  'auto_gps_auto_added': "Automatisch gespeichert: {name}",
  'auto_gps_permission_needed': "Für Live-GPS bitte Standortberechtigung erteilen.",
  'auto_gps_ble_id': "Bluetooth-ID",
};

const Map<String, String> kEnStrings = {
  'app_tagline': "Family, Home, Door & Road Security Center",
  'login_title': "Family Account Login",
  'login_phone_label': "Your Phone Number (Optional)",
  'login_code_label': "Family Group Code",
  'login_gdpr': "I agree to the GDPR / Explicit Consent and Location Sharing Terms",
  'login_button': "Sign In Now",
  'home_title': "Registered",
  'tooltip_safety_tools': "Global Safety Tools",
  'tooltip_admin_center': "Admin Control Center",
  'tooltip_general_settings': "General Settings",
  'tooltip_share_app': "Share App / Invite",
  'tooltip_user_manual': "User Manual",
  'tooltip_more': "More",
  'exit_lock_button': "Exit / Lock",
  'fab_add': "Add",
  'filter_all': "All",
  'cat_kisi': "People",
  'cat_evIci': "Indoor",
  'default_ev_ici_camera_name': "Indoor Camera",
  'cat_evKapisi': "Front Door",
  'cat_araba': "Car",
  'cat_laptopPc': "Laptop / PC",
  'cat_cepTelefonu': "Mobile Phone",
  'item_menu_14': "14 Menus",
  'item_menu_14_protect': "14 Menus + Protection",
  'item_battery': "Battery: %{battery}",
  'exit_dialog_title': "Exit / Lock",
  'exit_lock_close_title': "Lock and Close",
  'exit_lock_close_sub': "Locks the app and closes it using SystemNavigator.pop().",
  'exit_logout_title': "Sign Out and Lock",
  'exit_logout_sub': "Ends the family session and returns to the login screen.",
  'exit_reset_title': "Reset Session Data",
  'exit_reset_sub': "Signs out and clears local records and lock settings.",
  'generic_ok': "OK",
  'generic_cancel': "Cancel",
  'generic_save': "Save",
  'generic_close': "Close",
  'alarm_stop': "Stop Alarm",
  'alarm_stop_close': "Stop Alarm / Close",
  'incoming_duress_title': "Emergency / Silent Distress (DURESS)",
  'incoming_alarm_title': "Admin Broadcast Alarm",
  'incoming_broadcast_title': "Admin Announcement",
  'incoming_sos_title': "Emergency SOS: {sender}",
  'incoming_sos_empty': "Emergency notification received.",
  'incoming_duress_body': "{sender} sent a silent distress signal!\n{detail}\n{location}",
  'incoming_duress_sos_priority': "High-priority SOS call received.",
  'incoming_duress_gps_label': "Live GPS update:",
  'incoming_location': "Location: {coords}",
  'incoming_no_location': "Location could not be obtained.",
  'device_alarm_title': "🚨 DEVICE ALARM",
  'device_alarm_default': "Remote loud alarm is sounding!",
  'device_lock_title': "🔒 DEVICE LOCKED / LOST",
  'device_lock_default': "This device has been reported lost. Please contact our family if found.",
  'device_unlock_button': "Unlock",
  'add_dialog_title': "Add New Person / Home / Door / Car / Laptop / Phone",
  'add_category_label': "Select Category",
  'add_cat_kisi': "People (Person / Family Member)",
  'add_cat_evIci': "Indoor / Workplace Camera",
  'add_cat_evKapisi': "Front Door Camera",
  'add_cat_araba': "Car / Dashcam Camera",
  'add_cat_laptopPc': "Laptop / PC (Remote Camera + Theft Tracking)",
  'add_cat_cepTelefonu': "Mobile Phone (Remote Camera + Theft Tracking)",
  'add_name_label': "Name (e.g. Living Room Camera, Car 2)",
  'add_location_label': "Location / Description",
  'add_camera_label': "Camera RTSP/HTTP/WebRTC Link or Phone No",
  'add_default_subtitle': "Registered Device",
  'add_default_status': "Active",
  'settings_title': "General App Settings",
  'settings_group_title': "1. Family Group & Roles",
  'settings_group_line': "Admin: +49 170 0000000 • Invite Code: {code}",
  'settings_gps_title': "2. GPS & Battery Optimization",
  'gps_5': "5 Seconds (Live Tracking)",
  'gps_30': "30 Seconds (Balanced)",
  'gps_120': "2 Minutes (Power Saving)",
  'settings_sos': "3. SOS Alarm That Breaks Silent Mode",
  'settings_camera': "4. Camera & Network (RTSP / ONVIF / WireGuard)",
  'settings_camera_sub': "Remote access tunnel and hardware acceleration active",
  'settings_travel': "5. Permission & Travel Automation",
  'settings_ghost': "6. GDPR Timed Privacy / Break Mode",
  'settings_cache': "7. Offline Cache & Encrypted Vault",
  'settings_cache_sub': "Flutter Secure Storage Active",
  'lock_section_title': "App Lock & Biometric Security",
  'lock_bio_available': "Biometric hardware (fingerprint / face recognition) is available.",
  'lock_bio_unavailable': "Biometric hardware is unavailable or not enrolled on this device.",
  'lock_active_mode': "Active Mode: {mode}",
  'lock_pin_status': "PIN Code: {pin} • Secret Distress PIN: {duress}",
  'lock_pin_not_set': "Not set",
  'lock_pin_set': "Set ({digits} digits)",
  'lock_duress_off': "Off",
  'lock_duress_on': "Active",
  'lock_info_text': "After 3 failed PIN attempts the front camera silently takes a photo and saves it to /storage/emulated/0/Download/Family-R/. When the secret distress PIN is entered, the app opens normally while sending a high-priority SOS and live GPS to the family in the background.",
  'lock_set_pin': "Set PIN Code",
  'lock_change_pin': "Change PIN Code",
  'lock_set_duress': "Set Secret Distress PIN",
  'lock_change_duress': "Change / Remove Secret Distress PIN",
  'lock_test_bio': "Test Biometrics",
  'lock_mode_none': "None (Direct Entry - Default)",
  'lock_mode_pin': "Login with PIN Code",
  'lock_mode_bio': "Fingerprint / Face Recognition (Biometric)",
  'lock_mode_pin_bio': "PIN + Biometrics Together",
  'lock_short_none': "Unlocked",
  'lock_short_pin': "PIN Code",
  'lock_short_bio': "Biometric",
  'lock_short_pin_bio': "PIN + Biometric",
  'lock_pin_dialog_title': "Set / Change App PIN Code",
  'lock_pin_label': "App PIN Code",
  'lock_pin_helper': "Leave empty to remove (4-8 digits)",
  'lock_pin_rule': "4-8 digit number",
  'lock_pin_confirm_label': "{label} (Repeat)",
  'lock_pin_err_format': "PIN must be a 4-8 digit number.",
  'lock_pin_err_match': "PIN codes do not match.",
  'lock_pin_err_same_duress': "The secret distress PIN cannot be the same as the normal PIN.",
  'lock_pin_saved': "App PIN code saved.",
  'lock_duress_dialog_title': "Secret Distress (Duress) PIN Code",
  'lock_duress_label': "Secret Distress PIN Code",
  'lock_duress_removed': "Secret distress PIN removed.",
  'lock_duress_saved': "Secret distress PIN saved. Entering this PIN opens the app and silently sends SOS + live GPS to the family.",
  'lock_bio_unavailable_mode': "Biometric authentication is unavailable on this device. Choose PIN or PIN + Biometric.",
  'lock_bio_fallback': "Biometric hardware is currently unavailable; PIN code will be used as fallback.",
  'lock_pin_create_title': "Create App PIN Code",
  'lock_pin_create_label': "New PIN Code",
  'lock_mode_saved': "App lock mode saved: {mode}",
  'lock_bio_test_reason': "Family-R biometric verification test",
  'lock_bio_test_ok': "Biometric verification successful.",
  'lock_bio_test_fail': "Biometric verification failed or was cancelled.",
  'admin_section_title': "Admin Control Center",
  'admin_section_desc': "With the admin PIN code (default 1001), publish forced updates, view / remotely delete family members and devices, and send announcements or alarms to the whole group.",
  'admin_open_button': "Open Admin Control Center",
  'safety_section_title': "Global Smart Safety Tools",
  'safety_section_desc': "Automatic accident / fall detection, timed security guard (check-in), local network camera scanner, country-specific emergency numbers and a multilingual emergency health card.",
  'safety_open_button': "Open Safety Tools",
  'share_section_title': "Share App / Invite",
  'share_section_desc': "Share the ready invitation message in the selected language, your family group code and the GitHub APK download link with one tap via WhatsApp, Email, SMS or your contacts.",
  'share_button': "Share App / Invite",
  'share_dialog_title': "Share App / Invite",
  'share_family_code': "Family Group Code: {code}",
  'share_invite_preview': "Invitation Message Preview",
  'share_whatsapp': "Share via WhatsApp",
  'share_email': "Send via Email",
  'share_sms': "Send via SMS",
  'share_contacts': "Contacts / Other Apps",
  'share_qr_button': "Show Invite as QR Code",
  'share_copy': "Copy Invitation Text",
  'share_copied': "Invitation text copied to clipboard.",
  'share_code_copied': "Family group code copied.",
  'share_qr_title': "Invite via QR Code",
  'share_qr_hint': "Your family member can scan this QR code to download the app and join the group code.",
  'share_action_failed': "Sharing could not be opened. Please try again.",
  'share_email_subject': "Family-R Family Security App Invitation",
  'share_invite_message': "I use the Family-R security app for our family. Family Group Code to join: {family_code}\nDownload Android APK: {apk_link}\nGitHub: {github_link}",
  'share_loading': "Preparing family group code...",
  'language_section_title': "Language Management & Load New Language Pack",
  'language_section_desc': "Switch instantly between built-in TR / DE / EN languages; download and activate Français, Español, Русский or العربية with one tap, or upload your own JSON language pack.",
  'language_current': "Active Language: {language}",
  'language_builtin_title': "Built-in Languages (Instant Switch)",
  'language_extra_title': "Downloadable Extra Language Packs",
  'language_custom_title': "Custom JSON Language Pack",
  'language_download': "Download",
  'language_activate': "Activate",
  'language_active_badge': "Active",
  'language_downloading': "Downloading...",
  'language_pack_activated': "{language} language pack downloaded and activated.",
  'language_download_failed': "Language pack could not be downloaded.",
  'language_upload_button': "Upload JSON Language Pack",
  'language_import_dialog_title': "Upload JSON Language Pack",
  'language_import_hint': "Choose a JSON file or paste the language pack content here. Example: {\"code\":\"it\",\"name\":\"Italiano\",\"native_name\":\"Italiano\",\"flag\":\"🇮🇹\",\"strings\":{\"home_title\":\"Registrati\"}}",
  'language_pick_file': "Choose File",
  'language_import_button': "Import",
  'language_invalid_json': "Invalid language pack JSON. At least a 'strings' dictionary and a 2-8 character language code are required.",
  'language_imported': "{language} custom language pack uploaded and activated.",
  'language_remove': "Remove",
  'language_removed': "Language pack removed.",
  'language_custom_badge': "Custom",
  'language_upload_desc': "Upload your own translation as JSON; missing keys are automatically completed with English/Turkish texts.",
  'language_pack_installed': "Installed",
  'language_builtin_badge': "Built-in",
  'manual_title': "User Manual",
  'manual_subtitle': "An 15-part guide to using Family-R safely and completely",
  'manual_section1_title': "1. Mandatory Phone System Settings",
  'manual_section1_body': "• Go to Settings > Apps > Family-R > Permissions and select 'Allow all the time' for Location.\n• In battery settings, enable 'Unrestricted' / 'Allow background battery usage' for Family-R; on Samsung devices enable 'Exclude from sleep mode' and auto-start.\n• Grant Camera, Microphone, Notifications, Contacts and SMS permissions. Use the button below to open the phone app settings directly.",
  'manual_section2_title': "2. Family Group & Second Phone Pairing (FAM-2026-R)",
  'manual_section2_body': "• The family group is created on the admin phone; the default invite code is FAM-2026-R and the current code is shown under General Settings > Family Group.\n• Install Family-R on the second phone, enter the same Family Group Code on the login screen and tick the GDPR consent.\n• Once both devices appear in the same group, location, camera, walkie-talkie and SOS notifications are shared instantly.",
  'manual_section3_title': "3. Indoor, Front Door & Car Camera Connection",
  'manual_section3_body': "• Add the RTSP/HTTP/WebRTC address for Indoor, Front Door and Car cameras, e.g. rtsp://user:password@192.168.1.50:554/stream1.\n• The Wi-Fi Network Scanner automatically finds RTSP/ONVIF cameras on the same network; with Live, Multi and Global Nearby Cameras options you can watch one camera, several at once or nearby surrounding cameras.\n• Front door cameras highlight two-way audio and motion alerts, while car cameras highlight parking/collision recording.",
  'manual_section4_title': "4. Laptop / PC & Mobile Phone Camera + Theft Protection",
  'manual_section4_body': "• In the Laptop / PC category, save the webcam stream link (HTTP/RTSP) or remote access address; if the device goes offline, theft tracking begins.\n• An old/backup phone in the Mobile Phone category can be used for front-rear camera streaming and location sharing.\n• With Theft Protection enabled, you can trigger a remote Alarm, Lock/Lost notice, location tracking and a front camera evidence photo; evidence is saved to the Download/Family-R/ folder.",
  'manual_section5_title': "5. Comprehensive ID Card & Camera Document Scanning",
  'manual_section5_body': "• Keep the person's ID card, driver's licence, passport, blood type and emergency contact details up to date on the Identity Card screen.\n• Photograph documents with the Scan Document feature; the PDF/JPG output is saved to the device's Download/Family-R/ folder and stored in the secure vault.\n• You can share, delete or add new document scans whenever needed.",
  'manual_section6_title': "6. Push-to-Talk Walkie-Talkie, Traffic Accident Detection & Safety Guard",
  'manual_section6_body': "• Push-to-Talk Walkie-Talkie provides instant voice communication with phones in the same family group; Wi-Fi or mobile data is sufficient.\n• Traffic Accident Detection uses the accelerometer to detect a sudden crash/fall, starts a countdown and sends a location SOS to the family if not cancelled.\n• Safety Guard (Check-In Timer) waits for confirmation within the set time; if time expires, an automatic emergency alert is broadcast.",
  'manual_section7_title': "7. App Lock, Secret Threat PIN, Virus Shield & Safe Exit",
  'manual_section7_body': "• For App Lock choose one of None, PIN, Fingerprint / Face Recognition or PIN + Biometric modes.\n• Secret Threat PIN (Duress PIN): different from the normal PIN; when entered under threat the app opens normally while silently sending SOS and live GPS to the family in the background. After 3 wrong PIN attempts the front camera silently captures a photo.\n• Virus Shield / Real-Time Security monitors root, debuggers and malicious links. Use the Safe Exit menu to lock and close the app or clear the session.",
  'manual_section8_title': "8. Admin Control Center & Publishing Forced Update (Force Update)",
  'manual_section8_body': "• Enter the Admin Control Center with the admin PIN code (default 1453); view family members and devices, delete remotely, and send announcements or a group alarm.\n• When publishing a Forced Update (Force Update), enter the minimum version number, update note and APK download link.\n• When family members open the app with an older version, the update screen appears without a close option and downloading the new APK becomes mandatory.",
   'manual_section9_title': "9. Kurulum & İzin Sihirbazı",
   'manual_section9_body': "• Ayarlar > Kurulum & İzin Sihirbazı veya ilk açılışta izin sihirbazı gösterilir; Konum (Her Zaman), Kamera, Mikrofon, Bildirimler, Bluetooth & Yakındaki Cihazlar ve Pil Optimizasyonu izinleri tek ekrandan istenir.\n• Her satırda 'İzin Ver' butonu ile izin istenir, 'İzin Verildi' ile onaylanır; Tüm izinler verilirse 'Kurulumu Tamamla ve Başla' ile uygulama başlar.\n• Pil Optimizasyonu satırında sistem ayarları açma butonu bulunur.",
   'manual_section10_title': "10. Öğretmen Bölümü (Sınıf/Öğrenci/Rapor/Tarama)",
   'manual_section10_body': "• Evrensellik ana ekrandaki 'Öğretmen' butonuyla öğretmen girişi (PIN: 1001) yapılır; öğretmen adı ve şifre güvenli kasada saklanır.\n• Öğretmen Sınıf CRUD, öğrenci ekleme/bırakma, profil fotoğrafı (kamera/Galeri) ve öğrenci kartı (kimlik, sağlık, adres, telefonlar, belge tarama) yönetir.\n• Rapor editörü metin/dosya içe aktarımı, kaydet, kaydet-yeniden, yeni dosya ve yazdırma destekler.",
   'manual_section11_title': "11. Evrensel Yazıcı (Drucker)",
   'manual_section11_body': "• Tüm Android sistem yazıcılarından (Wi-Fi, Bluetooth, USB, Ağ) evrensel yazıcı seçilebilir; PrinterService tüm cihazları tanır.\n• Rapor editörü, öğrenci kartı, polis raporu ve kimlik kartı ekranlarında 'Yazdır (Drucker)' butonu kullanılabilir.",
   'manual_section12_title': "12. Oto GPS/Bluetooth Araç Keşfi",
   'manual_section12_body': "• Ana ekrandaki 'Oto GPS Keşfi' butonu ile çevredeki araç Bluetooth/OBD-II ve BLE GPS etiketleri taranır; sinyal gücü baz alınır.\n• Bulunan araçlar Kaydet & Takip Et ile kaydedilip canlı takip, park konumu ve hız limiti uyarılarıyla yönetilir.",
   'manual_section13_title': "13. Yönetici PİN (1001) & Zorunlu Update",
   'manual_section13_body': "• Yönetici PİN kodu (varsayılan 1001) ile Yönetici Kontrol Merkezi'ye girilir; zorunlu güncelleme yayınlanabilir.\n• Aile üyeleri eski sürümle açarsa güncelleme ekranı gösterilir ve yeni APK indirilmesi zorunlu olur.",
   'manual_section14_title': "14. Şifreli Yedekleme",
   'manual_section14_body': "• Genel Ayarlar > Şifreli Yedekle bölümünden tüm kimlik kartları, kamera linkleri, aile kodu ve ayarlar tek şifreli dosyada kaydedilir.\n• Yedeği Geri Yükle ile güvenli geri yüklenebilir.",
   'manual_section15_title': "15. Acil SOS Widget",
   'manual_section15_body': "• Ana ekrana ACİL SOS Widget'ı eklemek için 'SOS Widget' butonu kullanılır; widget cihazda bir kez eklenirse yeniden eklenebilir.\n• SOS tetiklenirse widget üzerinden anlık acil durum bildirilir.",
   'manual_section16_title': "16. Tüm Harita (Single Map View)",
   'manual_section16_body': "• Ana ekrandaki 'Tüm Harita' butonu tüm kayıtlı kişileri, evleri, arabaları, laptopları ve cep telefonlarını tek OpenStreetMap görünümünde gösterir.\n• Her öğenin renkli ikonu ve pil yüzdesi eş zamanlı gösterilir; 'Yeni Ekle' ile yeni kayıt eklenebilir.\n• Aile üyesi konumu anlık güncellenir ve Supabase'e senkronize edilir.",
   'manual_section17_title': "17. Acil Sağlık Kartı (Emergency Health Card)",
   'manual_section17_body': "• Kimlik & Kart (14) ekranında doğum tarihi, uyruk, engelli durumu, fiziksel ölçümler, sağlık sigortası ve konuşulan diller eklenebilir.\n• 'Acil Sağlık Kartı' tuşuyla çok dilli (TR / DE / EN) tam ekran sağlık kartı açılır ve ambulance/polis araması yapılabilir.\n• Bilgiler Şifreli Yedekleme ile kaydedilir ve Supabase'e yüklenir.",
   'manual_section18_title': "18. Polis Raporu ve Yazdırma",
   'manual_section18_body': "• 'Polis Raporu' ekranı son GPS konumu, pil durumu, seri no/IMEI, kimlik ve kanıt fotoğraflarıyla PDF oluşturur.\n• Rapor /storage/emulated/0/Download/Family-R/ klasörüne kaydedilir ve paylaşılır.\n• Yazdır (Drucker) butonu ile sistem yazıcısına gönderilebilir.",
  'manual_open_settings': "Open Phone App Settings",
  'manual_settings_open_failed': "Could not open phone settings. Please go to Settings > Apps > Family-R.",
  'shield_card_title': "Real-Time Security Shield",
  'shield_scanning': "Scanning...",
  'shield_last_scan': "Last scan: {time} ? {status}",
  'shield_secure': "PROTECTED",
  'shield_needs_review': "REVIEW REQUIRED",
  'shield_rescan': "Rescan",
  'shield_root_title': "Root / su Binary Check",
  'shield_root_ok': "No root / su binary found",
  'shield_root_found': "Suspicious root binaries: {items}",
  'shield_debug_title': "Debug Traces",
  'shield_debug_ok': "No debugger attached",
  'shield_debug_found': "Debugger attached (TracerPid / Debugger)",
  'shield_build_title': "Secure Build",
  'shield_build_ok': "Release / secure build",
  'shield_build_debug': "Debuggable / debug build detected",
  'shield_link_title': "Malicious Redirect Filter",
  'shield_link_ok': "javascript: and file:// redirects blocked",
  'shield_link_blocked': "{count} malicious redirects blocked ? Last: {last}",
  'lock_screen_title': "Family-R Secure Login",
  'lock_screen_pin_label': "PIN Code",
  'lock_screen_pin_open': "Open with PIN",
  'lock_screen_bio_open': "Open with Fingerprint / Face Recognition",
  'lock_screen_err_bio_bio': "Biometric verification failed. Try again.",
  'lock_screen_err_bio_pin': "Biometric verification failed. You can enter your PIN.",
  'lock_screen_err_pin': "Incorrect PIN code. Please try again.",
  'auto_gps_button': "Auto GPS Discovery",
  'auto_gps_title': "Auto GPS & Vehicle Tracking Center",
  'auto_gps_radar_section': "1. Nearby Vehicle Bluetooth / OBD-II & GPS Tag Radar",
  'auto_gps_radar_desc': "Scan nearby vehicle systems, OBD-II modules and BLE GPS trackers with signal strength; save and start tracking as a Car or Person with one tap.",
  'auto_gps_scan_start': "Start Scan",
  'auto_gps_scan_stop': "Stop Scan",
  'auto_gps_scanning': "Scanning...",
  'auto_gps_no_devices': "No devices found yet. Start the scan.",
  'auto_gps_save_track': "Save & Track",
  'auto_gps_saved_badge': "Saved",
  'auto_gps_saved': "{name} saved and added to live tracking.",
  'auto_gps_already_saved': "This device is already in the saved list.",
  'auto_gps_signal': "Signal: {rssi} dBm",
  'auto_gps_kind_obd': "OBD-II Vehicle Module",
  'auto_gps_kind_car': "Vehicle System / Dashcam",
  'auto_gps_kind_gps': "BLE GPS Tracker",
  'auto_gps_kind_unknown': "BLE Tag / Tracker",
  'auto_gps_bt_off': "Bluetooth is off or required permissions were not granted.",
  'auto_gps_bt_unsupported': "This device does not support Bluetooth LE scanning.",
  'auto_gps_bt_error': "Bluetooth scan could not be started: {error}",
  'auto_gps_cloud_section': "2. Family Cloud GPS Device Auto Discovery",
  'auto_gps_cloud_desc': "Scans Supabase family_items records connected to the same family code and adds missing phones and vehicles to the local list with one tap.",
  'auto_gps_cloud_refresh': "Refresh",
  'auto_gps_cloud_loading': "Scanning cloud...",
  'auto_gps_cloud_empty': "No new cloud devices found.",
  'auto_gps_cloud_add': "Add to List",
  'auto_gps_cloud_added': "{name} added to the list.",
  'auto_gps_cloud_requires_login': "A Supabase session is required for cloud discovery.",
  'auto_gps_settings_section': "3. Automatic GPS & Smart Park Settings",
  'auto_gps_auto_park': "Automatically save park location when leaving the car",
  'auto_gps_auto_park_desc': "When the vehicle stops, the latest GPS position is recorded as the parked location of the registered car.",
  'auto_gps_directions': "Directions to My Car",
  'auto_gps_no_car': "No registered car found in the list.",
  'auto_gps_directions_failed': "Directions could not be opened.",
  'auto_gps_interval_title': "Live GPS update interval",
  'auto_gps_interval_5': "5 sec",
  'auto_gps_interval_15': "15 sec",
  'auto_gps_interval_60': "60 sec",
  'auto_gps_speed_limit': "Maximum speed limit warning",
  'auto_gps_speed_limit_value': "Limit: {speed} km/h",
  'auto_gps_auto_save': "Automatically save newly detected GPS devices",
  'auto_gps_live_title': "Live Tracking",
  'auto_gps_live_waiting': "Waiting for GPS position...",
  'auto_gps_live_pos': "Location: {lat}, {lng}",
  'auto_gps_live_speed': "Speed: {speed} km/h",
  'auto_gps_speed_warning': "Speed limit exceeded: {speed} km/h",
  'auto_gps_settings_saved': "Settings saved.",
  'auto_gps_park_saved': "Park location saved: {name}",
  'auto_gps_auto_added': "Automatically saved: {name}",
  'auto_gps_permission_needed': "Grant location permission for live GPS.",
  'auto_gps_ble_id': "Bluetooth ID",
};

// ---------------------------------------------------------------------------
// Localization engine
// ---------------------------------------------------------------------------

class AppLocalizations extends ChangeNotifier {
  AppLocalizations._();

  static final AppLocalizations instance = AppLocalizations._();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _languageKey = 'family_r_language_code';
  static const String _packsKey = 'family_r_extra_language_packs';

  static const Map<String, Map<String, String>> _builtInMaps = {
    'tr': kTrStrings,
    'de': kDeStrings,
    'en': kEnStrings,
  };

  String _code = 'tr';
  bool _initialized = false;
  final Map<String, Map<String, String>> _extraStrings = {};
  final Map<String, LanguageInfo> _extraInfo = {};

  static AppLocalizations of(BuildContext context) => LocalizationScope.of(context);

  String get currentCode => _code;
  bool get isRtl => _code == 'ar' || (_extraInfo[_code]?.rtl ?? false);
  bool get isInitialized => _initialized;

  LanguageInfo get currentInfo {
    final builtIn = languageInfoForCode(_code);
    if (builtIn != null) return builtIn;
    return _extraInfo[_code] ??
        const LanguageInfo(code: 'tr', nativeName: 'Türkçe', englishName: 'Turkish', flag: '🇹🇷', builtIn: true);
  }

  /// Extra language that is currently active (null when a built-in is active).
  LanguageInfo? get extraActiveInfo {
    if (_builtInMaps.containsKey(_code)) return null;
    return _extraInfo[_code];
  }

  List<LanguageInfo> get installedExtraLanguages {
    final result = <LanguageInfo>[];
    for (final info in kDownloadableLanguages) {
      if (_extraStrings.containsKey(info.code)) result.add(info);
    }
    for (final entry in _extraInfo.entries) {
      if (languageInfoForCode(entry.key) == null && _extraStrings.containsKey(entry.key)) {
        result.add(entry.value);
      }
    }
    return result;
  }

  bool isInstalled(String code) => _builtInMaps.containsKey(code) || _extraStrings.containsKey(code);

  LanguageInfo infoFor(String code) {
    final builtIn = languageInfoForCode(code);
    if (builtIn != null) return builtIn;
    return _extraInfo[code] ??
        LanguageInfo(code: code, nativeName: code.toUpperCase(), englishName: code.toUpperCase(), flag: '🌐');
  }

  Map<String, String> _stringsFor(String code) {
    final builtIn = _builtInMaps[code];
    if (builtIn != null) return builtIn;
    return _extraStrings[code] ?? const {};
  }

  String t(String key, [Map<String, String>? vars]) {
    String? value = _stringsFor(_code)[key];
    value ??= _extraStrings[_code]?[key];
    value ??= kEnStrings[key];
    value ??= kTrStrings[key];
    value ??= key;
    if (vars != null && vars.isNotEmpty) {
      for (final entry in vars.entries) {
        value = value!.replaceAll('{${entry.key}}', entry.value);
      }
    }
    return value!;
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      final rawPacks = await _storage.read(key: _packsKey);
      if (rawPacks != null && rawPacks.trim().isNotEmpty) {
        final decoded = jsonDecode(rawPacks);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final code = entry.key.toString().toLowerCase();
            final map = entry.value;
            if (map is! Map) continue;
            final strings = _extractStrings(Map<String, dynamic>.from(map));
            if (strings.isEmpty) continue;
            _extraStrings[code] = strings;
            final meta = _extractMeta(Map<String, dynamic>.from(map), code);
            _extraInfo[code] = meta;
          }
        }
      }
      final storedCode = (await _storage.read(key: _languageKey))?.trim().toLowerCase();
      if (storedCode != null && storedCode.isNotEmpty && isInstalled(storedCode)) {
        _code = storedCode;
      }
    } catch (_) {
      // Corrupt storage should never prevent the app from starting.
    }
    _initialized = true;
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    final normalized = code.trim().toLowerCase();
    if (!isInstalled(normalized)) return;
    if (_code == normalized) return;
    _code = normalized;
    notifyListeners();
    try {
      await _storage.write(key: _languageKey, value: normalized);
    } catch (_) {}
  }

  Future<bool> downloadAndActivate(LanguageInfo info) async {
    final code = info.code.toLowerCase();
    Map<String, dynamic>? parsed;
    // Try the online catalog first, then fall back to the bundled offline pack.
    try {
      final remote = Uri.parse(
        'https://raw.githubusercontent.com/Family-R/Family-R/main/assets/lang/$code.json',
      );
      final res = await http.get(remote).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    if (parsed == null) {
      try {
        final raw = await rootBundle.loadString('assets/lang/$code.json');
        final decoded = jsonDecode(raw);
        if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
      } catch (_) {
        return false;
      }
    }
    if (parsed == null) return false;
    final strings = _extractStrings(parsed);
    if (strings.isEmpty) return false;
    final meta = _extractMeta(parsed, code, fallback: info);
    _extraStrings[code] = strings;
    _extraInfo[code] = meta;
    _code = code;
    notifyListeners();
    await _persistPacks();
    try {
      await _storage.write(key: _languageKey, value: code);
    } catch (_) {}
    return true;
  }

  /// Imports a custom JSON language pack. Returns the imported language code or
  /// null when the JSON is invalid.
  Future<String?> importCustomPack(String rawJson) async {
    Map<String, dynamic>? parsed;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
    if (parsed == null) return null;
    final strings = _extractStrings(parsed);
    if (strings.isEmpty) return null;
    final code = (parsed['code'] ?? parsed['locale'] ?? parsed['lang'] ?? '').toString().trim().toLowerCase();
    if (!RegExp(r'^[a-z]{2,8}$').hasMatch(code)) return null;
    if (_builtInMaps.containsKey(code)) {
      // Custom packs may not overwrite built-in languages.
      return null;
    }
    final meta = _extractMeta(parsed, code);
    _extraStrings[code] = strings;
    _extraInfo[code] = meta;
    _code = code;
    notifyListeners();
    await _persistPacks();
    try {
      await _storage.write(key: _languageKey, value: code);
    } catch (_) {}
    return code;
  }

  Future<void> removeExtraPack(String code) async {
    if (_builtInMaps.containsKey(code)) return;
    _extraStrings.remove(code);
    _extraInfo.remove(code);
    if (_code == code) _code = 'tr';
    notifyListeners();
    await _persistPacks();
    try {
      await _storage.write(key: _languageKey, value: _code);
    } catch (_) {}
  }

  Future<void> _persistPacks() async {
    final payload = <String, dynamic>{};
    for (final entry in _extraStrings.entries) {
      final meta = _extraInfo[entry.key];
      payload[entry.key] = {
        'code': entry.key,
        'name': meta?.nativeName ?? entry.key.toUpperCase(),
        'native_name': meta?.nativeName ?? entry.key.toUpperCase(),
        'english_name': meta?.englishName ?? entry.key.toUpperCase(),
        'flag': meta?.flag ?? '🌐',
        'rtl': meta?.rtl ?? false,
        'strings': entry.value,
      };
    }
    try {
      await _storage.write(key: _packsKey, value: jsonEncode(payload));
    } catch (_) {}
  }

  static Map<String, String> _extractStrings(Map<String, dynamic> json) {
    final dynamic raw = json['strings'] ?? json['translations'] ?? json['messages'];
    final result = <String, String>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.value == null) continue;
        result[entry.key.toString()] = entry.value.toString();
      }
      return result;
    }
    // Flat JSON map support: every value must be a string and no metadata key
    // may be present (except metadata-ish keys which are ignored).
    const metaKeys = {
      'code', 'locale', 'lang', 'language', 'name', 'native_name', 'nativeName',
      'english_name', 'englishName', 'flag', 'rtl', 'direction',
    };
    for (final entry in json.entries) {
      if (metaKeys.contains(entry.key)) continue;
      if (entry.value is String) result[entry.key] = entry.value as String;
    }
    return result;
  }

  static LanguageInfo _extractMeta(
    Map<String, dynamic> json,
    String code, {
    LanguageInfo? fallback,
  }) {
    final known = languageInfoForCode(code) ?? fallback;
    final nativeName = (json['native_name'] ?? json['nativeName'] ?? json['name'] ?? known?.nativeName ?? code.toUpperCase()).toString();
    final english = (json['english_name'] ?? json['englishName'] ?? known?.englishName ?? nativeName).toString();
    final flag = (json['flag'] ?? known?.flag ?? '🌐').toString();
    final rtlRaw = json['rtl'];
    final direction = (json['direction'] ?? '').toString().toLowerCase();
    final rtl = rtlRaw == true || direction == 'rtl' || known?.rtl == true || code == 'ar' || code == 'he' || code == 'fa' || code == 'ur';
    return LanguageInfo(
      code: code,
      nativeName: nativeName,
      englishName: english,
      flag: flag,
      rtl: rtl,
    );
  }
}

class LocalizationScope extends InheritedNotifier<AppLocalizations> {
  const LocalizationScope({
    super.key,
    required AppLocalizations loc,
    required super.child,
  }) : super(notifier: loc);

  static AppLocalizations of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LocalizationScope>();
    return scope?.notifier ?? AppLocalizations.instance;
  }
}

// ---------------------------------------------------------------------------
// 3-way instant language selector (TR | DE | EN + active extra language)
// ---------------------------------------------------------------------------

class LanguageSelector extends StatelessWidget {
  final bool showExtraActive;
  const LanguageSelector({super.key, this.showExtraActive = true});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final languages = <LanguageInfo>[
      ...kBuiltInLanguages,
      if (showExtraActive && loc.extraActiveInfo != null) loc.extraActiveInfo!,
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF2AA8A8).withValues(alpha: 0.75)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final lang in languages)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Tooltip(
                message: lang.nativeName,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => AppLocalizations.instance.setLanguage(lang.code),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: loc.currentCode == lang.code ? const Color(0xFF2AA8A8) : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      lang.code.toUpperCase(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: loc.currentCode == lang.code ? Colors.black : Colors.white70,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
