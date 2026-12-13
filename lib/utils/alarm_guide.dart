import '../l10n/lang.dart';

/// Phone families that need the same settings to let an alarm ring with the app closed.
enum PhoneFamily { tecno, xiaomi, oppo, vivo, samsung, huawei, stock, generic }

/// Which family a phone belongs to, from `Build.MANUFACTURER` / `Build.BRAND` (case-insensitive, either may be empty).
PhoneFamily phoneFamilyOf(String manufacturer, [String brand = '']) {
  bool any(Iterable<String> names) {
    final m = manufacturer.toLowerCase().trim();
    final b = brand.toLowerCase().trim();
    return names.any((x) => m == x || b == x || m.contains(x) || b.contains(x));
  }

  if (any(['tecno', 'infinix', 'itel', 'transsion'])) return PhoneFamily.tecno;
  if (any(['xiaomi', 'redmi', 'poco', 'blackshark'])) return PhoneFamily.xiaomi;
  if (any(['realme', 'oppo', 'oneplus'])) return PhoneFamily.oppo;
  if (any(['vivo', 'iqoo'])) return PhoneFamily.vivo;
  if (any(['samsung'])) return PhoneFamily.samsung;
  if (any(['huawei', 'honor'])) return PhoneFamily.huawei;
  if (any(['google', 'motorola', 'nokia', 'hmd', 'sony', 'asus'])) {
    return PhoneFamily.stock;
  }
  return PhoneFamily.generic;
}

/// Brands whose phones are known to stop alarms of apps in the background: they get a one-time nudge to this screen.
/// (OnePlus shares ColorOS's steps but is not nudged.)
bool brandKillsAlarms(String manufacturer, [String brand = '']) {
  final s = '${manufacturer.toLowerCase()} ${brand.toLowerCase()}';
  const names = [
    'tecno',
    'infinix',
    'itel',
    'transsion',
    'xiaomi',
    'redmi',
    'poco',
    'realme',
    'oppo',
    'vivo',
    'iqoo',
  ];
  return names.any(s.contains);
}

/// One numbered instruction, in both languages.
class GuideStep {
  const GuideStep(this.en, this.bn);
  final String en, bn;
  String get text => tr(en, bn);
}

class AlarmGuide {
  const AlarmGuide(this.family, this.titleEn, this.titleBn, this.steps);
  final PhoneFamily family;
  final String titleEn, titleBn;
  final List<GuideStep> steps;
  String get title => tr(titleEn, titleBn);
}

// The last two steps are the same for every phone.
const _lockInRecents = GuideStep(
  'Open the recent apps screen, find Gochano Life and lock it (pull the card down or tap the lock icon) so the phone never closes it.',
  'রিসেন্ট অ্যাপস খুলে গোছানো লাইফ খুঁজুন এবং লক করে দিন (কার্ড নিচে টানুন বা লক আইকনে চাপুন), যাতে ফোন অ্যাপটা বন্ধ না করে।',
);
const _thenTest = GuideStep(
  'Come back here and press “Test my alarm”. Lock your screen and wait a minute.',
  'এখানে ফিরে এসে “অ্যালার্ম টেস্ট করুন” চাপুন। স্ক্রিন লক করে এক মিনিট অপেক্ষা করুন।',
);

AlarmGuide alarmGuideFor(PhoneFamily family) => switch (family) {
  PhoneFamily.tecno => const AlarmGuide(
    PhoneFamily.tecno,
    'Tecno · Infinix · itel',
    'টেকনো · ইনফিনিক্স · আইটেল',
    [
      GuideStep(
        'Open Settings → Apps → Gochano Life → Battery and choose “Unrestricted” (on some phones: “No restrictions”).',
        'সেটিংস → অ্যাপস → গোছানো লাইফ → ব্যাটারি খুলে “Unrestricted” বেছে নিন (কিছু ফোনে: “No restrictions”)।',
      ),
      GuideStep(
        'Open Phone Master → Autostart management (on some phones: Settings → Apps → Autostart) and turn Gochano Life on.',
        'Phone Master → Autostart management খুলুন (কিছু ফোনে: সেটিংস → অ্যাপস → Autostart) এবং গোছানো লাইফ চালু করুন।',
      ),
      GuideStep(
        'Open Settings → Battery and turn off Power saving / Ultra power saving.',
        'সেটিংস → ব্যাটারি খুলে Power saving / Ultra power saving বন্ধ করুন।',
      ),
      _lockInRecents,
      _thenTest,
    ],
  ),
  PhoneFamily.xiaomi => const AlarmGuide(
    PhoneFamily.xiaomi,
    'Xiaomi · Redmi · POCO',
    'শাওমি · রেডমি · পোকো',
    [
      GuideStep(
        'Open Settings → Apps → Manage apps → Gochano Life → Autostart and turn it on.',
        'সেটিংস → অ্যাপস → Manage apps → গোছানো লাইফ → Autostart খুলে চালু করুন।',
      ),
      GuideStep(
        'On the same page open “Battery saver” and choose “No restrictions”.',
        'একই পেজে “Battery saver” খুলে “No restrictions” বেছে নিন।',
      ),
      GuideStep(
        'On the same page open “Other permissions” and allow “Show on Lock screen” and “Display pop-up windows while running in the background”.',
        'একই পেজে “Other permissions” খুলে “Show on Lock screen” আর “Display pop-up windows while running in the background” চালু করুন।',
      ),
      GuideStep(
        'Open Settings → Notifications → Gochano Life and make sure notifications are on.',
        'সেটিংস → নোটিফিকেশন → গোছানো লাইফ খুলে নোটিফিকেশন চালু আছে কি না দেখুন।',
      ),
      _lockInRecents,
      _thenTest,
    ],
  ),
  PhoneFamily.oppo => const AlarmGuide(
    PhoneFamily.oppo,
    'Realme · Oppo · OnePlus',
    'রিয়েলমি · অপো · ওয়ানপ্লাস',
    [
      GuideStep(
        'Open Settings → Apps → App management → Gochano Life → App info and turn on “Allow auto-launch” (also called “Auto launch”).',
        'সেটিংস → অ্যাপস → App management → গোছানো লাইফ খুলে “Allow auto-launch” (বা “Auto launch”) চালু করুন।',
      ),
      GuideStep(
        'On the same page open “Battery usage” and turn on “Allow background activity”.',
        'একই পেজে “Battery usage” খুলে “Allow background activity” চালু করুন।',
      ),
      GuideStep(
        'Open Settings → Battery, find Gochano Life and choose “Don’t optimise” (or “Allow background activity”).',
        'সেটিংস → ব্যাটারি খুলে গোছানো লাইফ খুঁজুন এবং “Don’t optimise” (বা “Allow background activity”) বেছে নিন।',
      ),
      _lockInRecents,
      _thenTest,
    ],
  ),
  PhoneFamily.vivo => const AlarmGuide(
    PhoneFamily.vivo,
    'Vivo · iQOO',
    'ভিভো · আইকিউ',
    [
      GuideStep(
        'Open Settings → Battery → Background power consumption management and allow Gochano Life (also called “High background power consumption”).',
        'সেটিংস → ব্যাটারি → Background power consumption management খুলে গোছানো লাইফ-কে অনুমতি দিন (একে “High background power consumption”-ও বলে)।',
      ),
      GuideStep(
        'Open Settings → Apps → Autostart (or iManager → App manager → Autostart manager) and turn Gochano Life on.',
        'সেটিংস → অ্যাপস → Autostart (বা iManager → App manager → Autostart manager) খুলে গোছানো লাইফ চালু করুন।',
      ),
      GuideStep(
        'Open Settings → Apps → Gochano Life → Battery and choose “Unrestricted”.',
        'সেটিংস → অ্যাপস → গোছানো লাইফ → ব্যাটারি খুলে “Unrestricted” বেছে নিন।',
      ),
      _lockInRecents,
      _thenTest,
    ],
  ),
  PhoneFamily.samsung => const AlarmGuide(
    PhoneFamily.samsung,
    'Samsung',
    'স্যামসাং',
    [
      GuideStep(
        'Open Settings → Battery (or Battery and device care) → Background usage limits.',
        'সেটিংস → ব্যাটারি (বা Battery and device care) → Background usage limits খুলুন।',
      ),
      GuideStep(
        'Open “Never sleeping apps” and add Gochano Life. If Gochano Life is in “Sleeping apps” or “Deep sleeping apps”, remove it.',
        '“Never sleeping apps”-এ গোছানো লাইফ যোগ করুন। গোছানো লাইফ “Sleeping apps” বা “Deep sleeping apps”-এ থাকলে সরিয়ে দিন।',
      ),
      GuideStep(
        'Open Settings → Apps → Gochano Life → Battery and choose “Unrestricted”.',
        'সেটিংস → অ্যাপস → গোছানো লাইফ → ব্যাটারি খুলে “Unrestricted” বেছে নিন।',
      ),
      _lockInRecents,
      _thenTest,
    ],
  ),
  PhoneFamily.huawei => const AlarmGuide(
    PhoneFamily.huawei,
    'Huawei · Honor',
    'হুয়াওয়ে · অনার',
    [
      GuideStep(
        'Open Settings → Battery → App launch and find Gochano Life.',
        'সেটিংস → ব্যাটারি → App launch খুলে গোছানো লাইফ খুঁজুন।',
      ),
      GuideStep(
        'Turn off “Manage automatically”, then turn on all three: Auto-launch, Secondary launch and Run in background.',
        '“Manage automatically” বন্ধ করে তিনটাই চালু করুন: Auto-launch, Secondary launch আর Run in background।',
      ),
      _lockInRecents,
      _thenTest,
    ],
  ),
  PhoneFamily.stock => const AlarmGuide(
    PhoneFamily.stock,
    'Google Pixel and similar phones',
    'গুগল পিক্সেল ও অনুরূপ ফোন',
    [
      GuideStep(
        'Open Settings → Apps → Gochano Life → App battery usage and choose “Unrestricted”.',
        'সেটিংস → অ্যাপস → গোছানো লাইফ → App battery usage খুলে “Unrestricted” বেছে নিন।',
      ),
      GuideStep(
        'Open Settings → Apps → Special app access → Alarms & reminders and allow Gochano Life.',
        'সেটিংস → অ্যাপস → Special app access → Alarms & reminders খুলে গোছানো লাইফ-কে অনুমতি দিন।',
      ),
      GuideStep(
        'Turn off Battery Saver while you test.',
        'টেস্টের সময় Battery Saver বন্ধ রাখুন।',
      ),
      _thenTest,
    ],
  ),
  PhoneFamily.generic => const AlarmGuide(
    PhoneFamily.generic,
    'Your phone',
    'আপনার ফোন',
    [
      GuideStep(
        'Open Settings → Apps → Gochano Life → Battery and choose “Unrestricted” (or “Don’t optimise”).',
        'সেটিংস → অ্যাপস → গোছানো লাইফ → ব্যাটারি খুলে “Unrestricted” (বা “Don’t optimise”) বেছে নিন।',
      ),
      GuideStep(
        'If your phone has an “Autostart”, “Auto-launch” or “Background activity” setting, turn it on for Gochano Life.',
        'আপনার ফোনে “Autostart”, “Auto-launch” বা “Background activity” থাকলে গোছানো লাইফ-এর জন্য চালু করুন।',
      ),
      GuideStep(
        'Turn off Battery Saver / Power saving while you test.',
        'টেস্টের সময় Battery Saver / Power saving বন্ধ রাখুন।',
      ),
      _lockInRecents,
      _thenTest,
    ],
  ),
};
