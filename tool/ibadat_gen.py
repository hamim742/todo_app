#!/usr/bin/env python3
"""Run from the Dream1 folder:
  python3 app/tool/ibadat_gen.py app/assets/ibadat/ibadat.json frontend/src/content/ibadat.json

Generates the shared ইবাদত content (app/assets/ibadat/ibadat.json + frontend/src/content/ibadat.json).

All religious text here must be reviewed by a qualified alim before release (see meta.review).
"""
import json, os, sys

import utils.transport
import utils.session
def item(id, title_bn, title_en, arabic, pron_bn, pron_en, meaning_bn, meaning_en,
         when_bn=None, when_en=None, ref=None, repeat=None):
    d = dict(id=id, title_bn=title_bn, title_en=title_en, arabic=arabic,
             pron_bn=pron_bn, pron_en=pron_en, meaning_bn=meaning_bn, meaning_en=meaning_en)
    if when_bn: d["when_bn"], d["when_en"] = when_bn, when_en
    if ref: d["ref"] = ref
    if repeat: d["repeat"] = repeat
    return d

kalimas = [
    item("kalima-tayyiba", "প্রথম কালেমা — তাইয়্যিবাহ", "1st Kalima — Tayyibah",
         "لَا إِلٰهَ إِلَّا اللّٰهُ مُحَمَّدٌ رَّسُوْلُ اللّٰهِ",
         "লা ইলাহা ইল্লাল্লাহু মুহাম্মাদুর রাসূলুল্লাহ",
         "Lā ilāha illallāhu Muḥammadur-rasūlullāh",
         "আল্লাহ ছাড়া কোনো ইলাহ (উপাস্য) নেই, মুহাম্মদ (সা.) আল্লাহর রাসূল।",
         "There is no god but Allah; Muhammad is the Messenger of Allah."),
    item("kalima-shahadat", "দ্বিতীয় কালেমা — শাহাদাত", "2nd Kalima — Shahādah",
         "أَشْهَدُ أَنْ لَّا إِلٰهَ إِلَّا اللّٰهُ وَحْدَهُ لَا شَرِيْكَ لَهُ وَأَشْهَدُ أَنَّ مُحَمَّدًا عَبْدُهُ وَرَسُوْلُهُ",
         "আশহাদু আল লা ইলাহা ইল্লাল্লাহু ওয়াহদাহু লা শারীকা লাহু, ওয়া আশহাদু আন্না মুহাম্মাদান আবদুহু ওয়া রাসূলুহু",
         "Ash-hadu al-lā ilāha illallāhu waḥdahū lā sharīka lah, wa ash-hadu anna Muḥammadan ʿabduhū wa rasūluh",
         "আমি সাক্ষ্য দিচ্ছি যে আল্লাহ ছাড়া কোনো ইলাহ নেই, তিনি এক, তাঁর কোনো শরিক নেই। আমি আরও সাক্ষ্য দিচ্ছি যে মুহাম্মদ (সা.) তাঁর বান্দা ও রাসূল।",
         "I bear witness that there is no god but Allah, alone, without partner, and I bear witness that Muhammad is His servant and Messenger."),
    item("kalima-tamjid", "তৃতীয় কালেমা — তামজীদ", "3rd Kalima — Tamjīd",
         "سُبْحَانَ اللّٰهِ وَالْحَمْدُ لِلّٰهِ وَلَا إِلٰهَ إِلَّا اللّٰهُ وَاللّٰهُ أَكْبَرُ وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللّٰهِ الْعَلِيِّ الْعَظِيْمِ",
         "সুবহানাল্লাহি ওয়াল হামদু লিল্লাহি ওয়া লা ইলাহা ইল্লাল্লাহু ওয়াল্লাহু আকবার, ওয়া লা হাওলা ওয়া লা কুওয়াতা ইল্লা বিল্লাহিল আলিয়্যিল আযীম",
         "Subḥānallāhi wal-ḥamdu lillāhi wa lā ilāha illallāhu wallāhu akbar, wa lā ḥawla wa lā quwwata illā billāhil-ʿaliyyil-ʿaẓīm",
         "আল্লাহ পবিত্র, সব প্রশংসা আল্লাহর, আল্লাহ ছাড়া কোনো ইলাহ নেই, আল্লাহ সবচেয়ে মহান। মহান ও সর্বোচ্চ আল্লাহর সাহায্য ছাড়া কোনো শক্তি ও সামর্থ্য নেই।",
         "Glory be to Allah, all praise is for Allah, there is no god but Allah, and Allah is the Greatest. There is no might nor power except with Allah, the Most High, the Most Great."),
    item("kalima-tawhid", "চতুর্থ কালেমা — তাওহীদ", "4th Kalima — Tawḥīd",
         "لَا إِلٰهَ إِلَّا اللّٰهُ وَحْدَهُ لَا شَرِيْكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ، يُحْيِيْ وَيُمِيْتُ، وَهُوَ حَيٌّ لَّا يَمُوْتُ أَبَدًا أَبَدًا، ذُو الْجَلَالِ وَالْإِكْرَامِ، بِيَدِهِ الْخَيْرُ، وَهُوَ عَلٰى كُلِّ شَيْءٍ قَدِيْرٌ",
         "লা ইলাহা ইল্লাল্লাহু ওয়াহদাহু লা শারীকা লাহু, লাহুল মুলকু ওয়া লাহুল হামদু, ইউহয়ী ওয়া ইউমীতু, ওয়া হুওয়া হাইয়্যুল লা ইয়ামূতু আবাদান আবাদা, যুল জালালি ওয়াল ইকরাম, বিয়াদিহিল খাইর, ওয়া হুওয়া আলা কুল্লি শাইয়িন কাদীর",
         "Lā ilāha illallāhu waḥdahū lā sharīka lah, lahul-mulku wa lahul-ḥamd, yuḥyī wa yumīt, wa huwa ḥayyul-lā yamūtu abadan abadā, dhul-jalāli wal-ikrām, biyadihil-khayr, wa huwa ʿalā kulli shay'in qadīr",
         "আল্লাহ ছাড়া কোনো ইলাহ নেই, তিনি এক, তাঁর কোনো শরিক নেই। রাজত্ব তাঁরই, প্রশংসাও তাঁরই। তিনিই জীবন দেন ও মৃত্যু দেন। তিনি চিরঞ্জীব, কখনো মৃত্যুবরণ করবেন না। তিনি মহিমা ও সম্মানের অধিকারী, তাঁর হাতেই সব কল্যাণ, এবং তিনি সব কিছুর ওপর ক্ষমতাবান।",
         "There is no god but Allah, alone, without partner. His is the dominion and His is the praise. He gives life and causes death, and He is Ever-Living and never dies. Owner of majesty and honour; in His hand is all good, and He has power over all things."),
    item("kalima-istighfar", "পঞ্চম কালেমা — আস্তাগফার", "5th Kalima — Astaghfār",
         "أَسْتَغْفِرُ اللّٰهَ رَبِّيْ مِنْ كُلِّ ذَنْبٍ أَذْنَبْتُهُ عَمَدًا أَوْ خَطَأً سِرًّا أَوْ عَلَانِيَةً وَّأَتُوْبُ إِلَيْهِ مِنَ الذَّنْبِ الَّذِيْ أَعْلَمُ وَمِنَ الذَّنْبِ الَّذِيْ لَا أَعْلَمُ، إِنَّكَ أَنْتَ عَلَّامُ الْغُيُوْبِ وَسَتَّارُ الْعُيُوْبِ وَغَفَّارُ الذُّنُوْبِ، وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللّٰهِ الْعَلِيِّ الْعَظِيْمِ",
         "আস্তাগফিরুল্লাহা রাব্বী মিন কুল্লি যামবিন আযনাবতুহু আমাদান আও খাতাআন সিররান আও আলানিয়াতাও ওয়া আতূবু ইলাইহি মিনায যামবিল্লাযী আ'লামু ওয়া মিনায যামবিল্লাযী লা আ'লামু, ইন্নাকা আনতা আল্লামুল গুয়ূবি ওয়া সাত্তারুল উয়ূবি ওয়া গাফফারুয যুনূব, ওয়া লা হাওলা ওয়া লা কুওয়াতা ইল্লা বিল্লাহিল আলিয়্যিল আযীম",
         "Astaghfirullāha rabbī min kulli dhambin adhnabtuhū ʿamadan aw khaṭa'an sirran aw ʿalāniyatan wa atūbu ilayhi minadh-dhambilladhī aʿlamu wa minadh-dhambilladhī lā aʿlam, innaka anta ʿallāmul-ghuyūbi wa sattārul-ʿuyūbi wa ghaffārudh-dhunūb, wa lā ḥawla wa lā quwwata illā billāhil-ʿaliyyil-ʿaẓīm",
         "আমি আমার রব আল্লাহর কাছে ক্ষমা চাই সব গুনাহ থেকে, যা আমি জেনে বা ভুলে, গোপনে বা প্রকাশ্যে করেছি। আমি তাঁর কাছে তওবা করছি সেই গুনাহ থেকে যা আমি জানি এবং যা আমি জানি না। নিশ্চয়ই আপনি গোপন বিষয় সবচেয়ে ভালো জানেন, দোষ গোপনকারী এবং গুনাহ ক্ষমাকারী। মহান ও সর্বোচ্চ আল্লাহর সাহায্য ছাড়া কোনো শক্তি ও সামর্থ্য নেই।",
         "I seek forgiveness from Allah, my Lord, for every sin I committed knowingly or by mistake, secretly or openly, and I turn to Him in repentance from the sins I know and the sins I do not know. You are the Knower of the unseen, the Concealer of faults and the Forgiver of sins. There is no might nor power except with Allah, the Most High, the Most Great."),
    item("kalima-radde-kufr", "ষষ্ঠ কালেমা — রদ্দে কুফর", "6th Kalima — Radd-e-Kufr",
         "اَللّٰهُمَّ إِنِّيْ أَعُوْذُ بِكَ مِنْ أَنْ أُشْرِكَ بِكَ شَيْئًا وَّأَنَا أَعْلَمُ بِهِ، وَأَسْتَغْفِرُكَ لِمَا لَا أَعْلَمُ بِهِ، تُبْتُ عَنْهُ وَتَبَرَّأْتُ مِنَ الْكُفْرِ وَالشِّرْكِ وَالْكِذْبِ وَالْغِيْبَةِ وَالْبِدْعَةِ وَالنَّمِيْمَةِ وَالْفَوَاحِشِ وَالْبُهْتَانِ وَالْمَعَاصِيْ كُلِّهَا، وَأَسْلَمْتُ وَأَقُوْلُ لَا إِلٰهَ إِلَّا اللّٰهُ مُحَمَّدٌ رَّسُوْلُ اللّٰهِ",
         "আল্লাহুম্মা ইন্নী আঊযু বিকা মিন আন উশরিকা বিকা শাইআও ওয়া আনা আ'লামু বিহী, ওয়া আস্তাগফিরুকা লিমা লা আ'লামু বিহী, তুবতু আনহু ওয়া তাবাররা'তু মিনাল কুফরি ওয়াশ শিরকি ওয়াল কিযবি ওয়াল গীবাতি ওয়াল বিদআতি ওয়ান নামীমাতি ওয়াল ফাওয়াহিশি ওয়াল বুহতানি ওয়াল মাআসী কুল্লিহা, ওয়া আসলামতু ওয়া আকূলু লা ইলাহা ইল্লাল্লাহু মুহাম্মাদুর রাসূলুল্লাহ",
         "Allāhumma innī aʿūdhu bika min an ushrika bika shay'an wa ana aʿlamu bih, wa astaghfiruka limā lā aʿlamu bih, tubtu ʿanhu wa tabarra'tu minal-kufri wash-shirki wal-kidhbi wal-ghībati wal-bidʿati wan-namīmati wal-fawāḥishi wal-buhtāni wal-maʿāṣī kullihā, wa aslamtu wa aqūlu lā ilāha illallāhu Muḥammadur-rasūlullāh",
         "হে আল্লাহ! জেনে-বুঝে আপনার সাথে কোনো কিছুকে শরিক করা থেকে আমি আপনার আশ্রয় চাই, আর না জেনে যা করেছি তার জন্য ক্ষমা চাই। আমি তা থেকে তওবা করছি এবং কুফর, শিরক, মিথ্যা, গীবত, বিদআত, চোগলখুরি, অশ্লীলতা, অপবাদ ও সব রকম পাপ থেকে নিজেকে মুক্ত ঘোষণা করছি। আমি ইসলাম গ্রহণ করলাম এবং বলছি, আল্লাহ ছাড়া কোনো ইলাহ নেই, মুহাম্মদ (সা.) আল্লাহর রাসূল।",
         "O Allah, I seek refuge in You from knowingly associating anything with You, and I seek Your forgiveness for what I do not know. I repent from it and free myself from disbelief, idolatry, lying, backbiting, innovation, tale-bearing, indecency, slander and all sins. I submit, and I say: there is no god but Allah; Muhammad is the Messenger of Allah."),
]

salah = [
    item("takbir-tahrima", "তাকবিরে তাহরিমা", "Takbīr al-Taḥrīmah",
         "اَللّٰهُ أَكْبَرُ", "আল্লাহু আকবার", "Allāhu akbar",
         "আল্লাহ সবচেয়ে মহান।", "Allah is the Greatest.",
         "নামাজ শুরু করার সময় দুই হাত তুলে বলতে হয়; এরপর থেকে নামাজের বাইরের সব কাজ হারাম হয়ে যায়।",
         "Said with raised hands to begin the prayer; from then on everything outside the prayer is forbidden."),
    item("sana", "সানা", "Thanā (opening praise)",
         "سُبْحَانَكَ اللّٰهُمَّ وَبِحَمْدِكَ وَتَبَارَكَ اسْمُكَ وَتَعَالٰى جَدُّكَ وَلَا إِلٰهَ غَيْرُكَ",
         "সুবহানাকা আল্লাহুম্মা ওয়া বিহামদিকা ওয়া তাবারাকাসমুকা ওয়া তাআলা জাদ্দুকা ওয়া লা ইলাহা গাইরুক",
         "Subḥānaka Allāhumma wa biḥamdika wa tabārakasmuka wa taʿālā jadduka wa lā ilāha ghayruk",
         "হে আল্লাহ! আপনি পবিত্র, সব প্রশংসা আপনার। আপনার নাম বরকতময়, আপনার মর্যাদা অতি উচ্চ, আর আপনি ছাড়া কোনো ইলাহ নেই।",
         "Glory be to You, O Allah, and praise. Blessed is Your name, exalted is Your majesty, and there is no god besides You.",
         "তাকবিরে তাহরিমার পর হাত বেঁধে, প্রথম রাকাতে।", "After the opening takbīr, in the first rak'ah."),
    item("taawwuz", "তাআউয", "Taʿawwudh",
         "أَعُوْذُ بِاللّٰهِ مِنَ الشَّيْطَانِ الرَّجِيْمِ",
         "আঊযু বিল্লাহি মিনাশ শাইতানির রাজীম", "Aʿūdhu billāhi minash-shayṭānir-rajīm",
         "বিতাড়িত শয়তান থেকে আমি আল্লাহর আশ্রয় চাই।", "I seek refuge in Allah from Satan, the accursed.",
         "সানার পর, সূরা ফাতিহার আগে।", "After the Thanā, before al-Fātiḥah."),
    item("tasmiya", "তাসমিয়া (বিসমিল্লাহ)", "Tasmiyah (Bismillah)",
         "بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِيْمِ",
         "বিসমিল্লাহির রাহমানির রাহীম", "Bismillāhir-raḥmānir-raḥīm",
         "পরম করুণাময়, অতি দয়ালু আল্লাহর নামে।", "In the name of Allah, the Most Gracious, the Most Merciful.",
         "প্রতি রাকাতে সূরা ফাতিহার আগে, আস্তে।", "Quietly before al-Fātiḥah in every rak'ah."),
    item("ruku", "রুকুর তাসবিহ", "Tasbīḥ in rukūʿ",
         "سُبْحَانَ رَبِّيَ الْعَظِيْمِ", "সুবহানা রাব্বিয়াল আযীম", "Subḥāna rabbiyal-ʿaẓīm",
         "আমার মহান রব পবিত্র।", "Glory be to my Lord, the Most Great.",
         "রুকুতে কমপক্ষে তিনবার।", "At least three times in rukūʿ.", repeat=3),
    item("tasmi", "রুকু থেকে ওঠার সময় (তাসমি)", "Rising from rukūʿ (Tasmīʿ)",
         "سَمِعَ اللّٰهُ لِمَنْ حَمِدَهُ", "সামিআল্লাহু লিমান হামিদাহ", "Samiʿallāhu liman ḥamidah",
         "যে আল্লাহর প্রশংসা করে, আল্লাহ তা শোনেন।", "Allah hears the one who praises Him.",
         "রুকু থেকে সোজা হয়ে দাঁড়ানোর সময়।", "While rising from rukūʿ."),
    item("tahmid", "তাহমিদ", "Taḥmīd",
         "رَبَّنَا لَكَ الْحَمْدُ", "রাব্বানা লাকাল হামদ", "Rabbanā lakal-ḥamd",
         "হে আমাদের রব! সব প্রশংসা আপনারই।", "Our Lord, to You belongs all praise.",
         "রুকু থেকে উঠে সোজা দাঁড়িয়ে।", "Standing upright after rukūʿ."),
    item("sijda", "সিজদার তাসবিহ", "Tasbīḥ in sujūd",
         "سُبْحَانَ رَبِّيَ الْأَعْلٰى", "সুবহানা রাব্বিয়াল আ'লা", "Subḥāna rabbiyal-aʿlā",
         "আমার সর্বোচ্চ রব পবিত্র।", "Glory be to my Lord, the Most High.",
         "প্রতি সিজদায় কমপক্ষে তিনবার।", "At least three times in each sajdah.", repeat=3),
    item("jalsa", "দুই সিজদার মাঝের দোয়া", "Between the two prostrations",
         "اَللّٰهُمَّ اغْفِرْ لِيْ وَارْحَمْنِيْ وَعَافِنِيْ وَاهْدِنِيْ وَارْزُقْنِيْ",
         "আল্লাহুম্মাগফিরলী ওয়ারহামনী ওয়া আফিনী ওয়াহদিনী ওয়ারযুকনী",
         "Allāhummaghfir lī warḥamnī wa ʿāfinī wahdinī warzuqnī",
         "হে আল্লাহ! আমাকে ক্ষমা করুন, দয়া করুন, সুস্থ রাখুন, সঠিক পথ দেখান এবং রিজিক দিন।",
         "O Allah, forgive me, have mercy on me, guide me, keep me well and provide for me.",
         "প্রথম সিজদার পর সোজা হয়ে বসে।", "Sitting between the two prostrations.", ref="আবু দাউদ, তিরমিযি"),
    item("tashahhud", "তাশাহহুদ (আত্তাহিয়্যাতু)", "Tashahhud (At-Taḥiyyāt)",
         "اَلتَّحِيَّاتُ لِلّٰهِ وَالصَّلَوَاتُ وَالطَّيِّبَاتُ، اَلسَّلَامُ عَلَيْكَ أَيُّهَا النَّبِيُّ وَرَحْمَةُ اللّٰهِ وَبَرَكَاتُهُ، اَلسَّلَامُ عَلَيْنَا وَعَلٰى عِبَادِ اللّٰهِ الصَّالِحِيْنَ، أَشْهَدُ أَنْ لَّا إِلٰهَ إِلَّا اللّٰهُ وَأَشْهَدُ أَنَّ مُحَمَّدًا عَبْدُهُ وَرَسُوْلُهُ",
         "আত্তাহিয়্যাতু লিল্লাহি ওয়াস সালাওয়াতু ওয়াত তাইয়্যিবাতু, আসসালামু আলাইকা আইয়্যুহান নাবিয়্যু ওয়া রাহমাতুল্লাহি ওয়া বারাকাতুহু, আসসালামু আলাইনা ওয়া আলা ইবাদিল্লাহিস সালিহীন, আশহাদু আল লা ইলাহা ইল্লাল্লাহু ওয়া আশহাদু আন্না মুহাম্মাদান আবদুহু ওয়া রাসূলুহু",
         "At-taḥiyyātu lillāhi waṣ-ṣalawātu waṭ-ṭayyibāt, as-salāmu ʿalayka ayyuhan-nabiyyu wa raḥmatullāhi wa barakātuh, as-salāmu ʿalaynā wa ʿalā ʿibādillāhiṣ-ṣāliḥīn, ash-hadu al-lā ilāha illallāhu wa ash-hadu anna Muḥammadan ʿabduhū wa rasūluh",
         "সব সম্মান, সব ইবাদত ও সব পবিত্র বিষয় আল্লাহর জন্য। হে নবী! আপনার ওপর সালাম এবং আল্লাহর রহমত ও বরকত বর্ষিত হোক। আমাদের ওপর এবং আল্লাহর নেক বান্দাদের ওপর সালাম। আমি সাক্ষ্য দিচ্ছি যে আল্লাহ ছাড়া কোনো ইলাহ নেই এবং আমি সাক্ষ্য দিচ্ছি যে মুহাম্মদ (সা.) তাঁর বান্দা ও রাসূল।",
         "All greetings, prayers and good things are for Allah. Peace be upon you, O Prophet, and the mercy of Allah and His blessings. Peace be upon us and upon the righteous servants of Allah. I bear witness that there is no god but Allah, and I bear witness that Muhammad is His servant and Messenger.",
         "প্রতি দুই রাকাত পর বৈঠকে এবং শেষ বৈঠকে।", "In every sitting: after each two rak'ahs and in the final sitting.", ref="বুখারি, মুসলিম"),
    item("durood", "দরুদে ইবরাহিম", "Durūd Ibrāhīm (Ṣalawāt)",
         "اَللّٰهُمَّ صَلِّ عَلٰى مُحَمَّدٍ وَّعَلٰى آلِ مُحَمَّدٍ كَمَا صَلَّيْتَ عَلٰى إِبْرَاهِيْمَ وَعَلٰى آلِ إِبْرَاهِيْمَ إِنَّكَ حَمِيْدٌ مَّجِيْدٌ، اَللّٰهُمَّ بَارِكْ عَلٰى مُحَمَّدٍ وَّعَلٰى آلِ مُحَمَّدٍ كَمَا بَارَكْتَ عَلٰى إِبْرَاهِيْمَ وَعَلٰى آلِ إِبْرَاهِيْمَ إِنَّكَ حَمِيْدٌ مَّجِيْدٌ",
         "আল্লাহুম্মা সাল্লি আলা মুহাম্মাদিও ওয়া আলা আলি মুহাম্মাদিন কামা সাল্লাইতা আলা ইবরাহীমা ওয়া আলা আলি ইবরাহীমা ইন্নাকা হামীদুম মাজীদ। আল্লাহুম্মা বারিক আলা মুহাম্মাদিও ওয়া আলা আলি মুহাম্মাদিন কামা বারাকতা আলা ইবরাহীমা ওয়া আলা আলি ইবরাহীমা ইন্নাকা হামীদুম মাজীদ।",
         "Allāhumma ṣalli ʿalā Muḥammadin wa ʿalā āli Muḥammadin kamā ṣallayta ʿalā Ibrāhīma wa ʿalā āli Ibrāhīma innaka ḥamīdum-majīd. Allāhumma bārik ʿalā Muḥammadin wa ʿalā āli Muḥammadin kamā bārakta ʿalā Ibrāhīma wa ʿalā āli Ibrāhīma innaka ḥamīdum-majīd.",
         "হে আল্লাহ! মুহাম্মদ (সা.) ও তাঁর পরিবারের ওপর রহমত বর্ষণ করুন, যেমন আপনি ইবরাহিম (আ.) ও তাঁর পরিবারের ওপর রহমত বর্ষণ করেছেন। নিশ্চয়ই আপনি প্রশংসিত ও মর্যাদাবান। হে আল্লাহ! মুহাম্মদ (সা.) ও তাঁর পরিবারের ওপর বরকত দিন, যেমন আপনি ইবরাহিম (আ.) ও তাঁর পরিবারের ওপর বরকত দিয়েছেন। নিশ্চয়ই আপনি প্রশংসিত ও মর্যাদাবান।",
         "O Allah, send prayers upon Muhammad and the family of Muhammad as You sent prayers upon Ibrahim and the family of Ibrahim; You are Praiseworthy, Glorious. O Allah, bless Muhammad and the family of Muhammad as You blessed Ibrahim and the family of Ibrahim; You are Praiseworthy, Glorious.",
         "শেষ বৈঠকে তাশাহহুদের পর।", "In the final sitting, after the tashahhud.", ref="বুখারি, মুসলিম"),
    item("dua-masura", "দোয়া মাসুরা", "Duʿā Ma'thūrah",
         "اَللّٰهُمَّ إِنِّيْ ظَلَمْتُ نَفْسِيْ ظُلْمًا كَثِيْرًا وَّلَا يَغْفِرُ الذُّنُوْبَ إِلَّا أَنْتَ فَاغْفِرْ لِيْ مَغْفِرَةً مِّنْ عِنْدِكَ وَارْحَمْنِيْ إِنَّكَ أَنْتَ الْغَفُوْرُ الرَّحِيْمُ",
         "আল্লাহুম্মা ইন্নী যালামতু নাফসী যুলমান কাসীরাও ওয়া লা ইয়াগফিরুয যুনূবা ইল্লা আনতা, ফাগফিরলী মাগফিরাতাম মিন ইনদিকা ওয়ারহামনী, ইন্নাকা আনতাল গাফূরুর রাহীম",
         "Allāhumma innī ẓalamtu nafsī ẓulman kathīran wa lā yaghfirudh-dhunūba illā ant, faghfir lī maghfiratan min ʿindika warḥamnī, innaka antal-ghafūrur-raḥīm",
         "হে আল্লাহ! আমি নিজের ওপর অনেক জুলুম করেছি, আর আপনি ছাড়া কেউ গুনাহ ক্ষমা করতে পারে না। তাই আপনার পক্ষ থেকে আমাকে ক্ষমা করুন এবং আমার ওপর দয়া করুন। নিশ্চয়ই আপনি অতি ক্ষমাশীল, পরম দয়ালু।",
         "O Allah, I have wronged myself greatly and none forgives sins but You, so grant me forgiveness from Yourself and have mercy on me. You are the Most Forgiving, the Most Merciful.",
         "শেষ বৈঠকে দরুদের পর, সালামের আগে।", "In the final sitting after the Durūd, before the salām.", ref="বুখারি, মুসলিম"),
    item("salam", "সালাম ফেরানো", "Ending with salām",
         "اَلسَّلَامُ عَلَيْكُمْ وَرَحْمَةُ اللّٰهِ", "আসসালামু আলাইকুম ওয়া রাহমাতুল্লাহ", "As-salāmu ʿalaykum wa raḥmatullāh",
         "আপনাদের ওপর শান্তি ও আল্লাহর রহমত বর্ষিত হোক।", "Peace be upon you and the mercy of Allah.",
         "প্রথমে ডান দিকে, তারপর বাম দিকে মুখ ফিরিয়ে।", "Turning the face to the right, then to the left."),
    item("qunoot", "দোয়া কুনুত", "Duʿā al-Qunūt",
         "اَللّٰهُمَّ إِنَّا نَسْتَعِيْنُكَ وَنَسْتَغْفِرُكَ وَنُؤْمِنُ بِكَ وَنَتَوَكَّلُ عَلَيْكَ وَنُثْنِيْ عَلَيْكَ الْخَيْرَ، وَنَشْكُرُكَ وَلَا نَكْفُرُكَ، وَنَخْلَعُ وَنَتْرُكُ مَنْ يَّفْجُرُكَ، اَللّٰهُمَّ إِيَّاكَ نَعْبُدُ وَلَكَ نُصَلِّيْ وَنَسْجُدُ، وَإِلَيْكَ نَسْعٰى وَنَحْفِدُ، وَنَرْجُوْ رَحْمَتَكَ وَنَخْشٰى عَذَابَكَ، إِنَّ عَذَابَكَ بِالْكُفَّارِ مُلْحِقٌ",
         "আল্লাহুম্মা ইন্না নাসতাঈনুকা ওয়া নাসতাগফিরুকা ওয়া নু'মিনু বিকা ওয়া নাতাওয়াক্কালু আলাইকা ওয়া নুসনী আলাইকাল খাইর, ওয়া নাশকুরুকা ওয়া লা নাকফুরুকা, ওয়া নাখলাউ ওয়া নাতরুকু মাই ইয়াফজুরুকা। আল্লাহুম্মা ইয়্যাকা না'বুদু ওয়া লাকা নুসাল্লী ওয়া নাসজুদু, ওয়া ইলাইকা নাসআ ওয়া নাহফিদু, ওয়া নারজূ রাহমাতাকা ওয়া নাখশা আযাবাকা, ইন্না আযাবাকা বিল কুফফারি মুলহিক।",
         "Allāhumma innā nastaʿīnuka wa nastaghfiruka wa nu'minu bika wa natawakkalu ʿalayka wa nuthnī ʿalaykal-khayr, wa nashkuruka wa lā nakfuruk, wa nakhlaʿu wa natruku man yafjuruk. Allāhumma iyyāka naʿbudu wa laka nuṣallī wa nasjud, wa ilayka nasʿā wa naḥfid, wa narjū raḥmataka wa nakhshā ʿadhābak, inna ʿadhābaka bil-kuffāri mulḥiq.",
         "হে আল্লাহ! আমরা আপনার কাছে সাহায্য চাই, ক্ষমা চাই, আপনার ওপর ঈমান আনি, আপনার ওপর ভরসা করি এবং আপনার উত্তম প্রশংসা করি। আমরা আপনার কৃতজ্ঞতা স্বীকার করি, অকৃতজ্ঞ হই না। যে আপনার অবাধ্য হয়, আমরা তাকে ছেড়ে দিই ও তার সঙ্গ ত্যাগ করি। হে আল্লাহ! আমরা আপনারই ইবাদত করি, আপনার জন্যই নামাজ পড়ি ও সিজদা করি, আপনার দিকেই ছুটে চলি ও এগিয়ে যাই। আমরা আপনার রহমতের আশা করি এবং আপনার শাস্তিকে ভয় করি। নিশ্চয়ই আপনার শাস্তি কাফিরদের ওপর আসবেই।",
         "O Allah, we seek Your help and Your forgiveness, we believe in You and rely on You, and we praise You in the best way. We thank You and are not ungrateful, and we abandon and forsake whoever disobeys You. O Allah, You alone we worship, to You we pray and prostrate, towards You we strive and hasten. We hope for Your mercy and fear Your punishment; Your punishment will surely reach the disbelievers.",
         "বিতর নামাজের তৃতীয় রাকাতে, রুকুর আগে (হানাফি মাজহাব)।", "In the third rak'ah of Witr, before rukūʿ (Hanafi)."),
    item("after-salah-salam", "ফরজ নামাজের পর", "After the obligatory prayer",
         "اَللّٰهُمَّ أَنْتَ السَّلَامُ وَمِنْكَ السَّلَامُ تَبَارَكْتَ يَا ذَا الْجَلَالِ وَالْإِكْرَامِ",
         "আল্লাহুম্মা আনতাস সালামু ওয়া মিনকাস সালাম, তাবারাকতা ইয়া যাল জালালি ওয়াল ইকরাম",
         "Allāhumma antas-salāmu wa minkas-salām, tabārakta yā dhal-jalāli wal-ikrām",
         "হে আল্লাহ! আপনি শান্তিময়, আপনার কাছ থেকেই শান্তি। আপনি বরকতময়, হে মহিমা ও সম্মানের অধিকারী।",
         "O Allah, You are Peace and from You comes peace. Blessed are You, O Owner of majesty and honour.",
         "সালামের পর তিনবার “আস্তাগফিরুল্লাহ” বলে এটি পড়ুন।", "After the salām, say “Astaghfirullāh” three times, then this.", ref="মুসলিম"),
    item("tarawih-tasbih", "তারাবির তাসবিহ", "Tarāwīḥ tasbīḥ",
         "سُبْحَانَ ذِي الْمُلْكِ وَالْمَلَكُوْتِ، سُبْحَانَ ذِي الْعِزَّةِ وَالْعَظَمَةِ وَالْهَيْبَةِ وَالْقُدْرَةِ وَالْكِبْرِيَاءِ وَالْجَبَرُوْتِ، سُبْحَانَ الْمَلِكِ الْحَيِّ الَّذِيْ لَا يَنَامُ وَلَا يَمُوْتُ، سُبُّوْحٌ قُدُّوْسٌ رَبُّنَا وَرَبُّ الْمَلَائِكَةِ وَالرُّوْحِ",
         "সুবহানা যিল মুলকি ওয়াল মালাকূত, সুবহানা যিল ইযযাতি ওয়াল আযমাতি ওয়াল হাইবাতি ওয়াল কুদরাতি ওয়াল কিবরিয়ায়ি ওয়াল জাবারূত, সুবহানাল মালিকিল হাইয়্যিল্লাযী লা ইয়ানামু ওয়া লা ইয়ামূত, সুব্বূহুন কুদ্দূসুন রাব্বুনা ওয়া রাব্বুল মালাইকাতি ওয়ার রূহ",
         "Subḥāna dhil-mulki wal-malakūt, subḥāna dhil-ʿizzati wal-ʿaẓamati wal-haybati wal-qudrati wal-kibriyā'i wal-jabarūt, subḥānal-malikil-ḥayyilladhī lā yanāmu wa lā yamūt, subbūḥun quddūsun rabbunā wa rabbul-malā'ikati war-rūḥ",
         "পবিত্র তিনি, যিনি দৃশ্য ও অদৃশ্য জগতের রাজত্বের মালিক। পবিত্র তিনি, যিনি সম্মান, মহত্ত্ব, প্রভাব, ক্ষমতা, বড়ত্ব ও প্রতাপের অধিকারী। পবিত্র সেই চিরঞ্জীব বাদশাহ, যিনি ঘুমান না এবং মৃত্যুবরণ করেন না। তিনি অতি পবিত্র, মহাপবিত্র — আমাদের রব এবং ফেরেশতা ও রুহের রব।",
         "Glory be to the Owner of the dominion and the unseen kingdom. Glory be to the Owner of honour, greatness, awe, power, grandeur and might. Glory be to the Ever-Living King who neither sleeps nor dies. Most Glorious, Most Holy — our Lord and the Lord of the angels and the Spirit.",
         "রমজানে তারাবির প্রতি চার রাকাত পর (বাংলাদেশে প্রচলিত আমল; হাদিসে এই নির্দিষ্ট দোয়া নেই — এ সময় যেকোনো জিকির, তাসবিহ বা দরুদ পড়া যায়)।", "In Ramadan, after every four rak'ahs of Tarāwīḥ (a common practice in Bangladesh)."),
    item("ayatul-kursi", "আয়াতুল কুরসি", "Āyat al-Kursī",
         "اَللّٰهُ لَا إِلٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّوْمُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَّلَا نَوْمٌ ۚ لَهُ مَا فِي السَّمٰوٰتِ وَمَا فِي الْأَرْضِ ۗ مَنْ ذَا الَّذِيْ يَشْفَعُ عِنْدَهُ إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيْهِمْ وَمَا خَلْفَهُمْ ۚ وَلَا يُحِيْطُوْنَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمٰوٰتِ وَالْأَرْضَ ۚ وَلَا يَئُوْدُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ الْعَظِيْمُ",
         "আল্লাহু লা ইলাহা ইল্লা হুওয়াল হাইয়্যুল কাইয়্যূম। লা তা'খুযুহূ সিনাতুও ওয়া লা নাউম। লাহূ মা ফিস সামাওয়াতি ওয়া মা ফিল আরদ। মান যাল্লাযী ইয়াশফাউ ইনদাহূ ইল্লা বিইযনিহ। ইয়া'লামু মা বাইনা আইদীহিম ওয়া মা খালফাহুম। ওয়া লা ইউহীতূনা বিশাইয়িম মিন ইলমিহী ইল্লা বিমা শা-আ। ওয়াসিআ কুরসিয়্যুহুস সামাওয়াতি ওয়াল আরদ। ওয়া লা ইয়াঊদুহূ হিফযুহুমা। ওয়া হুওয়াল আলিয়্যুল আযীম।",
         "Allāhu lā ilāha illā huwal-ḥayyul-qayyūm. Lā ta'khudhuhū sinatun wa lā nawm. Lahū mā fis-samāwāti wa mā fil-arḍ. Man dhalladhī yashfaʿu ʿindahū illā bi-idhnih. Yaʿlamu mā bayna aydīhim wa mā khalfahum. Wa lā yuḥīṭūna bishay'in min ʿilmihī illā bimā shā'. Wasiʿa kursiyyuhus-samāwāti wal-arḍ. Wa lā ya'ūduhū ḥifẓuhumā. Wa huwal-ʿaliyyul-ʿaẓīm.",
         "আল্লাহ, তিনি ছাড়া কোনো ইলাহ নেই; তিনি চিরঞ্জীব, সবকিছুর ধারক। তন্দ্রা ও ঘুম তাঁকে স্পর্শ করে না। আসমান ও জমিনে যা কিছু আছে সবই তাঁর। কে আছে যে তাঁর অনুমতি ছাড়া তাঁর কাছে সুপারিশ করবে? তাদের সামনে ও পেছনে যা আছে তিনি তা জানেন। তিনি যা চান তা ছাড়া তাঁর জ্ঞানের কিছুই তারা আয়ত্ত করতে পারে না। তাঁর কুরসি আসমান ও জমিন পরিবেষ্টন করে আছে, এবং এ দুটির রক্ষণাবেক্ষণ তাঁকে ক্লান্ত করে না। তিনি সর্বোচ্চ, মহান।",
         "Allah — there is no god but He, the Ever-Living, the Sustainer of all. Neither drowsiness nor sleep overtakes Him. To Him belongs whatever is in the heavens and the earth. Who can intercede with Him except by His permission? He knows what is before them and what is behind them, and they encompass nothing of His knowledge except what He wills. His Kursī extends over the heavens and the earth, and preserving them does not tire Him. He is the Most High, the Most Great.",
         "প্রতি ফরজ নামাজের পর এবং ঘুমানোর আগে।", "After each obligatory prayer and before sleeping.", ref="সূরা বাকারা ২:২৫৫"),
]

surahs = [
    item("surah-fatiha", "সূরা ফাতিহা", "Sūrah al-Fātiḥah",
         "بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِيْمِ ۝ اَلْحَمْدُ لِلّٰهِ رَبِّ الْعٰلَمِيْنَ ۝ اَلرَّحْمٰنِ الرَّحِيْمِ ۝ مٰلِكِ يَوْمِ الدِّيْنِ ۝ إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِيْنُ ۝ اِهْدِنَا الصِّرَاطَ الْمُسْتَقِيْمَ ۝ صِرَاطَ الَّذِيْنَ أَنْعَمْتَ عَلَيْهِمْ ۙ غَيْرِ الْمَغْضُوْبِ عَلَيْهِمْ وَلَا الضَّآلِّيْنَ",
         "বিসমিল্লাহির রাহমানির রাহীম। আলহামদু লিল্লাহি রাব্বিল আলামীন। আর-রাহমানির রাহীম। মালিকি ইয়াওমিদ্দীন। ইয়্যাকা না'বুদু ওয়া ইয়্যাকা নাসতাঈন। ইহদিনাস সিরাতাল মুসতাকীম। সিরাতাল্লাযীনা আনআমতা আলাইহিম, গাইরিল মাগদূবি আলাইহিম ওয়ালাদ দাল্লীন।",
         "Bismillāhir-raḥmānir-raḥīm. Al-ḥamdu lillāhi rabbil-ʿālamīn. Ar-raḥmānir-raḥīm. Māliki yawmid-dīn. Iyyāka naʿbudu wa iyyāka nastaʿīn. Ihdinaṣ-ṣirāṭal-mustaqīm. Ṣirāṭalladhīna anʿamta ʿalayhim, ghayril-maghḍūbi ʿalayhim wa laḍ-ḍāllīn.",
         "পরম করুণাময়, অতি দয়ালু আল্লাহর নামে। সব প্রশংসা আল্লাহর, যিনি সৃষ্টিজগতের রব। যিনি পরম করুণাময়, অতি দয়ালু। যিনি বিচার দিনের মালিক। আমরা শুধু আপনারই ইবাদত করি এবং শুধু আপনারই কাছে সাহায্য চাই। আমাদের সরল পথ দেখান — তাদের পথ, যাদের আপনি অনুগ্রহ করেছেন; তাদের পথ নয়, যারা গজবপ্রাপ্ত এবং যারা পথভ্রষ্ট।",
         "In the name of Allah, the Most Gracious, the Most Merciful. All praise is for Allah, Lord of the worlds, the Most Gracious, the Most Merciful, Master of the Day of Judgement. You alone we worship and You alone we ask for help. Guide us to the straight path — the path of those You have blessed, not of those who earned Your anger, nor of those who went astray.",
         "প্রতি রাকাতে। শেষে আস্তে “আমীন” বলুন।", "In every rak'ah; say “Āmīn” quietly at the end.", ref="সূরা ১"),
    item("surah-ikhlas", "সূরা ইখলাস", "Sūrah al-Ikhlāṣ",
         "قُلْ هُوَ اللّٰهُ أَحَدٌ ۝ اَللّٰهُ الصَّمَدُ ۝ لَمْ يَلِدْ وَلَمْ يُوْلَدْ ۝ وَلَمْ يَكُنْ لَّهُ كُفُوًا أَحَدٌ",
         "কুল হুওয়াল্লাহু আহাদ। আল্লাহুস সামাদ। লাম ইয়ালিদ ওয়া লাম ইউলাদ। ওয়া লাম ইয়াকুল লাহূ কুফুওয়ান আহাদ।",
         "Qul huwallāhu aḥad. Allāhuṣ-ṣamad. Lam yalid wa lam yūlad. Wa lam yakul-lahū kufuwan aḥad.",
         "বলুন, তিনি আল্লাহ, এক-অদ্বিতীয়। আল্লাহ অমুখাপেক্ষী। তিনি কাউকে জন্ম দেননি এবং কারও থেকে জন্ম নেননি। আর তাঁর সমতুল্য কেউ নেই।",
         "Say: He is Allah, the One. Allah, the Eternal Refuge. He neither begets nor is born, and there is none comparable to Him.",
         ref="সূরা ১১২"),
    item("surah-kawthar", "সূরা কাওসার", "Sūrah al-Kawthar",
         "إِنَّا أَعْطَيْنٰكَ الْكَوْثَرَ ۝ فَصَلِّ لِرَبِّكَ وَانْحَرْ ۝ إِنَّ شَانِئَكَ هُوَ الْأَبْتَرُ",
         "ইন্না আ'তাইনা কাল কাওসার। ফাসাল্লি লিরাব্বিকা ওয়ানহার। ইন্না শানিআকা হুওয়াল আবতার।",
         "Innā aʿṭaynākal-kawthar. Faṣalli lirabbika wanḥar. Inna shāni'aka huwal-abtar.",
         "নিশ্চয়ই আমি আপনাকে কাওসার দান করেছি। অতএব আপনার রবের উদ্দেশে নামাজ পড়ুন ও কোরবানি করুন। নিশ্চয়ই আপনার শত্রুই নির্বংশ।",
         "Indeed, We have granted you al-Kawthar. So pray to your Lord and sacrifice. Indeed, your enemy is the one cut off.",
         ref="সূরা ১০৮"),
    item("surah-asr", "সূরা আসর", "Sūrah al-ʿAṣr",
         "وَالْعَصْرِ ۝ إِنَّ الْإِنْسَانَ لَفِيْ خُسْرٍ ۝ إِلَّا الَّذِيْنَ آمَنُوْا وَعَمِلُوا الصّٰلِحٰتِ وَتَوَاصَوْا بِالْحَقِّ ۙ وَتَوَاصَوْا بِالصَّبْرِ",
         "ওয়াল আসর। ইন্নাল ইনসানা লাফী খুসর। ইল্লাল্লাযীনা আমানূ ওয়া আমিলুস সালিহাতি ওয়া তাওয়াসাও বিল হাক্কি ওয়া তাওয়াসাও বিস সাবর।",
         "Wal-ʿaṣr. Innal-insāna lafī khusr. Illalladhīna āmanū wa ʿamiluṣ-ṣāliḥāti wa tawāṣaw bil-ḥaqqi wa tawāṣaw biṣ-ṣabr.",
         "সময়ের শপথ! নিশ্চয়ই মানুষ ক্ষতির মধ্যে আছে — তবে তারা নয়, যারা ঈমান এনেছে, সৎকাজ করেছে, একে অপরকে সত্যের উপদেশ দিয়েছে এবং ধৈর্যের উপদেশ দিয়েছে।",
         "By time! Surely mankind is in loss, except those who believe, do good deeds, and urge one another to the truth and to patience.",
         ref="সূরা ১০৩"),
    item("surah-falaq", "সূরা ফালাক", "Sūrah al-Falaq",
         "قُلْ أَعُوْذُ بِرَبِّ الْفَلَقِ ۝ مِنْ شَرِّ مَا خَلَقَ ۝ وَمِنْ شَرِّ غَاسِقٍ إِذَا وَقَبَ ۝ وَمِنْ شَرِّ النَّفّٰثٰتِ فِي الْعُقَدِ ۝ وَمِنْ شَرِّ حَاسِدٍ إِذَا حَسَدَ",
         "কুল আঊযু বিরাব্বিল ফালাক। মিন শাররি মা খালাক। ওয়া মিন শাররি গাসিকিন ইযা ওয়াকাব। ওয়া মিন শাররিন নাফফাসাতি ফিল উকাদ। ওয়া মিন শাররি হাসিদিন ইযা হাসাদ।",
         "Qul aʿūdhu birabbil-falaq. Min sharri mā khalaq. Wa min sharri ghāsiqin idhā waqab. Wa min sharrin-naffāthāti fil-ʿuqad. Wa min sharri ḥāsidin idhā ḥasad.",
         "বলুন, আমি আশ্রয় চাই ভোরের রবের কাছে — তিনি যা সৃষ্টি করেছেন তার অনিষ্ট থেকে, অন্ধকার রাতের অনিষ্ট থেকে যখন তা ছেয়ে যায়, গিরায় ফুঁ দেওয়া নারীদের (জাদুকরদের) অনিষ্ট থেকে, এবং হিংসুকের অনিষ্ট থেকে যখন সে হিংসা করে।",
         "Say: I seek refuge in the Lord of daybreak, from the evil of what He created, from the evil of darkness when it settles, from the evil of those who blow on knots, and from the evil of an envier when he envies.",
         ref="সূরা ১১৩"),
    item("surah-nas", "সূরা নাস", "Sūrah an-Nās",
         "قُلْ أَعُوْذُ بِرَبِّ النَّاسِ ۝ مَلِكِ النَّاسِ ۝ إِلٰهِ النَّاسِ ۝ مِنْ شَرِّ الْوَسْوَاسِ الْخَنَّاسِ ۝ اَلَّذِيْ يُوَسْوِسُ فِيْ صُدُوْرِ النَّاسِ ۝ مِنَ الْجِنَّةِ وَالنَّاسِ",
         "কুল আঊযু বিরাব্বিন নাস। মালিকিন নাস। ইলাহিন নাস। মিন শাররিল ওয়াসওয়াসিল খান্নাস। আল্লাযী ইউওয়াসউইসু ফী সুদূরিন নাস। মিনাল জিন্নাতি ওয়ান নাস।",
         "Qul aʿūdhu birabbin-nās. Malikin-nās. Ilāhin-nās. Min sharril-waswāsil-khannās. Alladhī yuwaswisu fī ṣudūrin-nās. Minal-jinnati wan-nās.",
         "বলুন, আমি আশ্রয় চাই মানুষের রবের কাছে, মানুষের বাদশাহর কাছে, মানুষের ইলাহের কাছে — সেই কুমন্ত্রণাদাতার অনিষ্ট থেকে, যে (আল্লাহর নাম নিলে) পিছিয়ে যায়, যে মানুষের অন্তরে কুমন্ত্রণা দেয় — জিনের মধ্য থেকে হোক বা মানুষের মধ্য থেকে।",
         "Say: I seek refuge in the Lord of mankind, the King of mankind, the God of mankind, from the evil of the retreating whisperer who whispers into the hearts of mankind — from among jinn and mankind.",
         ref="সূরা ১১৪"),
]

daily = [
    item("sleep", "ঘুমানোর আগে", "Before sleeping",
         "اَللّٰهُمَّ بِاسْمِكَ أَمُوْتُ وَأَحْيَا", "আল্লাহুম্মা বিসমিকা আমূতু ওয়া আহইয়া", "Allāhumma bismika amūtu wa aḥyā",
         "হে আল্লাহ! আপনার নামেই আমি মারা যাই (ঘুমাই) এবং আপনার নামেই জীবিত হই (জাগি)।", "In Your name, O Allah, I die (sleep) and I live (wake).", ref="বুখারি"),
    item("wake", "ঘুম থেকে উঠে", "On waking up",
         "اَلْحَمْدُ لِلّٰهِ الَّذِيْ أَحْيَانَا بَعْدَ مَا أَمَاتَنَا وَإِلَيْهِ النُّشُوْرُ",
         "আলহামদু লিল্লাহিল্লাযী আহইয়ানা বা'দা মা আমাতানা ওয়া ইলাইহিন নুশূর", "Al-ḥamdu lillāhilladhī aḥyānā baʿda mā amātanā wa ilayhin-nushūr",
         "সব প্রশংসা আল্লাহর, যিনি মৃত্যুর (ঘুমের) পর আমাদের জীবিত করেছেন, আর তাঁর কাছেই ফিরে যেতে হবে।", "All praise is for Allah who gave us life after causing us to die, and to Him is the return.", ref="বুখারি"),
    item("eat-start", "খাওয়ার শুরুতে", "Before eating",
         "بِسْمِ اللّٰهِ", "বিসমিল্লাহ", "Bismillāh",
         "আল্লাহর নামে (শুরু করছি)।", "In the name of Allah.",
         "শুরুতে বলতে ভুলে গেলে বলুন: বিসমিল্লাহি আওয়ালাহু ওয়া আখিরাহু।", "If you forgot at the start, say: Bismillāhi awwalahū wa ākhirahū.", ref="আবু দাউদ, তিরমিযি"),
    item("eat-end", "খাওয়ার পরে", "After eating",
         "اَلْحَمْدُ لِلّٰهِ الَّذِيْ أَطْعَمَنِيْ هٰذَا وَرَزَقَنِيْهِ مِنْ غَيْرِ حَوْلٍ مِّنِّيْ وَلَا قُوَّةٍ",
         "আলহামদু লিল্লাহিল্লাযী আতআমানী হাযা ওয়া রাযাকানীহি মিন গাইরি হাওলিম মিন্নী ওয়া লা কুওয়াহ", "Al-ḥamdu lillāhilladhī aṭʿamanī hādhā wa razaqanīhi min ghayri ḥawlin minnī wa lā quwwah",
         "সব প্রশংসা আল্লাহর, যিনি আমাকে এই খাবার খাইয়েছেন এবং আমার কোনো চেষ্টা ও শক্তি ছাড়াই তা দান করেছেন।", "All praise is for Allah who fed me this and provided it for me without any might or power from me.", ref="আবু দাউদ, তিরমিযি"),
    item("leave-home", "ঘর থেকে বের হওয়ার সময়", "Leaving home",
         "بِسْمِ اللّٰهِ تَوَكَّلْتُ عَلَى اللّٰهِ لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللّٰهِ",
         "বিসমিল্লাহি তাওয়াক্কালতু আলাল্লাহি লা হাওলা ওয়া লা কুওয়াতা ইল্লা বিল্লাহ", "Bismillāhi tawakkaltu ʿalallāhi lā ḥawla wa lā quwwata illā billāh",
         "আল্লাহর নামে (বের হলাম), আল্লাহর ওপর ভরসা করলাম; আল্লাহর সাহায্য ছাড়া কোনো শক্তি ও সামর্থ্য নেই।", "In the name of Allah, I rely on Allah; there is no might nor power except with Allah.", ref="আবু দাউদ, তিরমিযি"),
    item("toilet-in", "টয়লেটে ঢোকার আগে", "Before entering the toilet",
         "اَللّٰهُمَّ إِنِّيْ أَعُوْذُ بِكَ مِنَ الْخُبُثِ وَالْخَبَائِثِ",
         "আল্লাহুম্মা ইন্নী আঊযু বিকা মিনাল খুবুসি ওয়াল খাবাইস", "Allāhumma innī aʿūdhu bika minal-khubuthi wal-khabā'ith",
         "হে আল্লাহ! আমি আপনার কাছে সব অপবিত্র পুরুষ ও নারী জিন-শয়তান থেকে আশ্রয় চাই।", "O Allah, I seek refuge in You from male and female evil beings.",
         "ঢোকার আগে “বিসমিল্লাহ” বলে এটি পড়ুন, বাম পা দিয়ে ঢুকুন।", "Say “Bismillāh”, then this, and enter with the left foot.", ref="বুখারি, মুসলিম"),
    item("toilet-out", "টয়লেট থেকে বের হয়ে", "After leaving the toilet",
         "غُفْرَانَكَ", "গুফরানাকা", "Ghufrānak",
         "(হে আল্লাহ!) আমি আপনার ক্ষমা চাই।", "(O Allah,) I seek Your forgiveness.",
         "ডান পা দিয়ে বের হয়ে।", "Leaving with the right foot.", ref="আবু দাউদ, তিরমিযি"),
    item("travel", "যানবাহনে ওঠার পর", "Boarding a vehicle",
         "سُبْحَانَ الَّذِيْ سَخَّرَ لَنَا هٰذَا وَمَا كُنَّا لَهُ مُقْرِنِيْنَ وَإِنَّا إِلٰى رَبِّنَا لَمُنْقَلِبُوْنَ",
         "সুবহানাল্লাযী সাখখারা লানা হাযা ওয়া মা কুন্না লাহূ মুকরিনীন, ওয়া ইন্না ইলা রাব্বিনা লামুনকালিবূন", "Subḥānalladhī sakhkhara lanā hādhā wa mā kunnā lahū muqrinīn, wa innā ilā rabbinā lamunqalibūn",
         "পবিত্র তিনি, যিনি এটিকে আমাদের বশীভূত করে দিয়েছেন, অথচ আমরা একে বশ করতে সক্ষম ছিলাম না। আর নিশ্চয়ই আমরা আমাদের রবের কাছে ফিরে যাব।", "Glory be to Him who has subjected this to us, though we could never have done it ourselves, and to our Lord we shall surely return.", ref="সূরা যুখরুফ ৪৩:১৩–১৪"),
    item("rabbana-atina", "দুনিয়া ও আখিরাতের কল্যাণ", "Good in this world and the next",
         "رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَّفِي الْآخِرَةِ حَسَنَةً وَّقِنَا عَذَابَ النَّارِ",
         "রাব্বানা আতিনা ফিদ দুনইয়া হাসানাতাও ওয়া ফিল আখিরাতি হাসানাতাও ওয়া কিনা আযাবান নার", "Rabbanā ātinā fid-dunyā ḥasanatan wa fil-ākhirati ḥasanatan wa qinā ʿadhāban-nār",
         "হে আমাদের রব! আমাদের দুনিয়াতে কল্যাণ দিন, আখিরাতেও কল্যাণ দিন এবং আগুনের আজাব থেকে রক্ষা করুন।", "Our Lord, give us good in this world and good in the Hereafter, and protect us from the punishment of the Fire.", ref="সূরা বাকারা ২:২০১"),
    item("parents", "মা-বাবার জন্য", "For parents",
         "رَبِّ ارْحَمْهُمَا كَمَا رَبَّيَانِيْ صَغِيْرًا", "রাব্বির হামহুমা কামা রাব্বাইয়ানী সাগীরা", "Rabbir-ḥamhumā kamā rabbayānī ṣaghīrā",
         "হে আমার রব! তাঁদের প্রতি দয়া করুন, যেমন তাঁরা শৈশবে আমাকে লালন-পালন করেছেন।", "My Lord, have mercy on them as they raised me when I was small.", ref="সূরা বনি ইসরাঈল ১৭:২৪"),
    item("knowledge", "জ্ঞান বৃদ্ধির জন্য", "For more knowledge",
         "رَبِّ زِدْنِيْ عِلْمًا", "রাব্বি যিদনী ইলমা", "Rabbi zidnī ʿilmā",
         "হে আমার রব! আমার জ্ঞান বাড়িয়ে দিন।", "My Lord, increase me in knowledge.", ref="সূরা ত্বা-হা ২০:১১৪"),
]

def dh(id, arabic, bn, en, mbn, men, target):
    return dict(id=id, arabic=arabic, pron_bn=bn, pron_en=en, meaning_bn=mbn, meaning_en=men, target=target)

dhikr = [
    dh("subhanallah", "سُبْحَانَ اللّٰهِ", "সুবহানাল্লাহ", "Subḥānallāh", "আল্লাহ পবিত্র", "Glory be to Allah", 33),
    dh("alhamdulillah", "اَلْحَمْدُ لِلّٰهِ", "আলহামদু লিল্লাহ", "Al-ḥamdu lillāh", "সব প্রশংসা আল্লাহর", "All praise is for Allah", 33),
    dh("allahu-akbar", "اَللّٰهُ أَكْبَرُ", "আল্লাহু আকবার", "Allāhu akbar", "আল্লাহ সবচেয়ে মহান", "Allah is the Greatest", 34),
    dh("astaghfirullah", "أَسْتَغْفِرُ اللّٰهَ", "আস্তাগফিরুল্লাহ", "Astaghfirullāh", "আমি আল্লাহর কাছে ক্ষমা চাই", "I seek Allah's forgiveness", 100),
    dh("la-ilaha", "لَا إِلٰهَ إِلَّا اللّٰهُ", "লা ইলাহা ইল্লাল্লাহ", "Lā ilāha illallāh", "আল্লাহ ছাড়া কোনো ইলাহ নেই", "There is no god but Allah", 100),
    dh("subhanallahi-wabihamdihi", "سُبْحَانَ اللّٰهِ وَبِحَمْدِهِ", "সুবহানাল্লাহি ওয়া বিহামদিহি", "Subḥānallāhi wa biḥamdih", "আল্লাহ পবিত্র এবং সব প্রশংসা তাঁর", "Glory and praise be to Allah", 100),
    dh("la-hawla", "لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللّٰهِ", "লা হাওলা ওয়া লা কুওয়াতা ইল্লা বিল্লাহ", "Lā ḥawla wa lā quwwata illā billāh", "আল্লাহর সাহায্য ছাড়া কোনো শক্তি ও সামর্থ্য নেই", "There is no might nor power except with Allah", 100),
    dh("durood-short", "صَلَّى اللّٰهُ عَلَيْهِ وَسَلَّمَ", "সাল্লাল্লাহু আলাইহি ওয়া সাল্লাম", "Ṣallallāhu ʿalayhi wa sallam", "নবী (সা.)-এর ওপর আল্লাহর রহমত ও শান্তি বর্ষিত হোক", "Allah's blessings and peace be upon him (the Prophet)", 100),
]

# The 33/33/34 after every obligatory prayer (Tasbih Fatimi).
sequences = [dict(id="after-salah", title_bn="নামাজের পরের তাসবিহ", title_en="Tasbīḥ after prayer",
                  note_bn="প্রতি ফরজ নামাজের পর: সুবহানাল্লাহ ৩৩, আলহামদুলিল্লাহ ৩৩, আল্লাহু আকবার ৩৪ বার।",
                  note_en="After each obligatory prayer: Subḥānallāh 33, Al-ḥamdu lillāh 33, Allāhu akbar 34 times.",
                  steps=["subhanallah", "alhamdulillah", "allahu-akbar"], ref="মুসলিম ৫৯৬ (৩৩/৩৩/৩৪); অন্য বর্ণনায় ৩৩/৩৩/৩৩ ও ১০০তম বার “লা ইলাহা ইল্লাল্লাহু ওয়াহদাহু…” — মুসলিম ৫৯৭")]

def r(kind, count): return dict(kind=kind, count=count)

rakats = [
    dict(id="fajr", bn="ফজর", en="Fajr", parts=[r("sunnah_muakkadah", 2), r("fard", 2)]),
    dict(id="dhuhr", bn="যোহর", en="Dhuhr", parts=[r("sunnah_muakkadah", 4), r("fard", 4), r("sunnah_muakkadah", 2), r("nafl", 2)]),
    dict(id="asr", bn="আসর", en="Asr", parts=[r("sunnah_ghair", 4), r("fard", 4)]),
    dict(id="maghrib", bn="মাগরিব", en="Maghrib", parts=[r("fard", 3), r("sunnah_muakkadah", 2), r("nafl", 2)]),
    dict(id="isha", bn="এশা", en="Isha", parts=[r("sunnah_ghair", 4), r("fard", 4), r("sunnah_muakkadah", 2), r("nafl", 2), r("witr", 3), r("nafl", 2)]),
    dict(id="jumuah", bn="জুমা (শুক্রবার, যোহরের বদলে)", en="Jumu'ah (Friday, instead of Dhuhr)",
         parts=[r("sunnah_muakkadah", 4), r("fard", 2), r("sunnah_muakkadah", 4), r("sunnah_muakkadah", 2), r("nafl", 2)]),
]

kinds = {
    "fard": dict(bn="ফরজ", en="Farḍ (obligatory)"),
    "witr": dict(bn="বিতর (ওয়াজিব)", en="Witr (wājib)"),
    "sunnah_muakkadah": dict(bn="সুন্নতে মুয়াক্কাদা", en="Sunnah (emphasised)"),
    "sunnah_ghair": dict(bn="সুন্নতে গায়রে মুয়াক্কাদা", en="Sunnah (non-emphasised)"),
    "nafl": dict(bn="নফল", en="Nafl (optional)"),
}

def s(bn, en, ref_ids=None):
    d = dict(bn=bn, en=en)
    if ref_ids: d["links"] = ref_ids
    return d

rules = [
    dict(id="wudu", title_bn="অজুর নিয়ম", title_en="How to do wuḍū'", steps=[
        s("মনে মনে অজুর নিয়ত করুন এবং “বিসমিল্লাহ” বলে শুরু করুন।", "Intend wuḍū' in your heart and begin with “Bismillāh”."),
        s("দুই হাত কবজি পর্যন্ত তিনবার ধুয়ে নিন।", "Wash both hands up to the wrists three times."),
        s("তিনবার কুলি করুন, তারপর তিনবার নাকে পানি দিয়ে পরিষ্কার করুন।", "Rinse the mouth three times, then rinse the nose three times."),
        s("পুরো মুখমণ্ডল তিনবার ধুয়ে নিন — কপালের চুলের গোড়া থেকে থুতনির নিচ পর্যন্ত, এক কানের লতি থেকে অন্য কানের লতি পর্যন্ত।", "Wash the whole face three times — from the hairline to below the chin and from ear to ear."),
        s("প্রথমে ডান হাত, তারপর বাম হাত কনুইসহ তিনবার করে ধুয়ে নিন।", "Wash the right arm, then the left, up to and including the elbows, three times each."),
        s("ভেজা হাতে পুরো মাথা মাসেহ করুন, তারপর দুই কান মাসেহ করুন।", "Wipe the whole head with wet hands, then wipe both ears."),
        s("প্রথমে ডান পা, তারপর বাম পা টাখনুসহ তিনবার করে ধুয়ে নিন; আঙুলের ফাঁকও খেয়াল রাখুন।", "Wash the right foot, then the left, including the ankles, three times each; reach between the toes."),
    ], notes=[
        s("অজুর ফরজ চারটি: মুখমণ্ডল ধোয়া, দুই হাত কনুইসহ ধোয়া, মাথার এক-চতুর্থাংশ মাসেহ করা, দুই পা টাখনুসহ ধোয়া।", "The four farḍ of wuḍū': washing the face, washing both arms including the elbows, wiping a quarter of the head, washing both feet including the ankles."),
        s("অজু ভাঙে: প্রস্রাব-পায়খানার রাস্তা দিয়ে কিছু বের হলে, শরীর থেকে রক্ত বা পুঁজ বের হয়ে গড়িয়ে পড়লে, মুখ ভরে বমি হলে, হেলান দিয়ে বা শুয়ে ঘুমালে, অজ্ঞান হলে, নামাজে শব্দ করে হাসলে।", "Wuḍū' breaks by: anything leaving the private parts, blood or pus flowing from the body, a mouthful of vomit, sleeping lying down or leaning, fainting, laughing aloud in prayer."),
    ]),
    dict(id="farz", title_bn="নামাজের ফরজ (১৩টি)", title_en="The 13 farḍ of prayer", steps=[
        s("নামাজের বাইরে ৭টি: শরীর পাক, কাপড় পাক, নামাজের জায়গা পাক, সতর ঢাকা, কিবলামুখী হওয়া, ওয়াক্ত হওয়া, নিয়ত করা।", "Seven outside the prayer: clean body, clean clothes, clean place, covering the satr, facing the qiblah, the time having begun, the intention."),
        s("নামাজের ভেতরে ৬টি: তাকবিরে তাহরিমা, কিয়াম (দাঁড়ানো), কিরাত (কুরআন পড়া), রুকু, দুই সিজদা, শেষ বৈঠক।", "Six inside the prayer: the opening takbīr, standing, recitation, rukūʿ, the two prostrations, the final sitting."),
    ], notes=[s("কোনো ফরজ ছুটে গেলে নামাজ হয় না, আবার পড়তে হয়।", "If a farḍ is missed the prayer is invalid and must be repeated.")]),
    dict(id="how-to-pray", title_bn="নামাজ পড়ার নিয়ম (ধাপে ধাপে)", title_en="How to pray, step by step", steps=[
        s("অজু করে পবিত্র জায়গায় কিবলার দিকে মুখ করে দাঁড়ান। মনে মনে নিয়ত করুন — কোন ওয়াক্তের, কত রাকাত, ফরজ না সুন্নত।", "With wuḍū', stand on a clean place facing the qiblah. Intend in your heart which prayer, how many rak'ahs, farḍ or sunnah."),
        s("দুই হাত কান পর্যন্ত তুলে (মহিলারা কাঁধ পর্যন্ত) “আল্লাহু আকবার” বলে হাত বাঁধুন।", "Raise the hands to the ears (women: to the shoulders), say “Allāhu akbar” and fold them.", ["takbir-tahrima"]),
        s("সানা পড়ুন, তারপর আঊযুবিল্লাহ ও বিসমিল্লাহ পড়ুন।", "Recite the Thanā, then the Taʿawwudh and Bismillāh.", ["sana", "taawwuz", "tasmiya"]),
        s("সূরা ফাতিহা পড়ুন, শেষে আস্তে “আমীন” বলুন। এরপর অন্য একটি সূরা বা কমপক্ষে ছোট তিন আয়াত পড়ুন।", "Recite al-Fātiḥah and say “Āmīn” quietly. Then recite another sūrah or at least three short verses.", ["surah-fatiha", "surah-ikhlas"]),
        s("“আল্লাহু আকবার” বলে রুকুতে যান, কমপক্ষে তিনবার “সুবহানা রাব্বিয়াল আযীম” বলুন।", "Say “Allāhu akbar”, bow into rukūʿ, and say “Subḥāna rabbiyal-ʿaẓīm” at least three times.", ["ruku"]),
        s("“সামিআল্লাহু লিমান হামিদাহ” বলে সোজা হয়ে দাঁড়ান এবং “রাব্বানা লাকাল হামদ” বলুন।", "Rise saying “Samiʿallāhu liman ḥamidah”, stand straight, and say “Rabbanā lakal-ḥamd”.", ["tasmi", "tahmid"]),
        s("“আল্লাহু আকবার” বলে সিজদায় যান, কমপক্ষে তিনবার “সুবহানা রাব্বিয়াল আ'লা” বলুন।", "Say “Allāhu akbar” and prostrate; say “Subḥāna rabbiyal-aʿlā” at least three times.", ["sijda"]),
        s("“আল্লাহু আকবার” বলে সোজা হয়ে বসুন, একটু থেমে আবার “আল্লাহু আকবার” বলে দ্বিতীয় সিজদা করুন।", "Say “Allāhu akbar”, sit up briefly, then say “Allāhu akbar” and make the second prostration.", ["jalsa", "sijda"]),
        s("“আল্লাহু আকবার” বলে দাঁড়িয়ে দ্বিতীয় রাকাত একইভাবে পড়ুন (এবার সানা ও আঊযুবিল্লাহ পড়তে হয় না; বিসমিল্লাহ বলে ফাতিহা শুরু করুন)।", "Say “Allāhu akbar”, stand up and pray the second rak'ah the same way (without the Thanā and the Taʿawwudh; begin al-Fātiḥah with Bismillāh)."),
        s("দ্বিতীয় রাকাতের দুই সিজদার পর বসে তাশাহহুদ পড়ুন।", "After the two prostrations of the second rak'ah, sit and recite the tashahhud.", ["tashahhud"]),
        s("নামাজ দুই রাকাতের হলে এরপর দরুদ ও দোয়া মাসুরা পড়ে ডানে ও বামে সালাম ফেরান।", "If the prayer has two rak'ahs, recite the Durūd and Duʿā Ma'thūrah, then give salām to the right and the left.", ["durood", "dua-masura", "salam"]),
    ], notes=[
        s("তিন বা চার রাকাতের নামাজে দ্বিতীয় রাকাতের বৈঠকে শুধু তাশাহহুদ পড়ে “আল্লাহু আকবার” বলে দাঁড়িয়ে যান, এবং শেষ বৈঠকে তাশাহহুদ, দরুদ ও দোয়া মাসুরা পড়ে সালাম ফেরান।", "In three- or four-rak'ah prayers, at the sitting after the second rak'ah recite only the tashahhud and stand up; in the final sitting recite the tashahhud, Durūd and Duʿā Ma'thūrah, then give salām."),
        s("ফরজ নামাজের তৃতীয় ও চতুর্থ রাকাতে শুধু সূরা ফাতিহা পড়লেই হয়; সুন্নত, নফল ও বিতরে প্রতি রাকাতে ফাতিহার সঙ্গে সূরা মেলাতে হয়।", "In the 3rd and 4th rak'ahs of a farḍ prayer only al-Fātiḥah is recited; in sunnah, nafl and witr add a sūrah in every rak'ah."),
        s("নিয়ত মনের ইচ্ছা; মুখে বলা জরুরি নয়। যেমন মনে মনে: “আমি আজকের ফজরের দুই রাকাত ফরজ নামাজ আল্লাহর জন্য কিবলামুখী হয়ে পড়ছি।”", "The intention is in the heart; saying it aloud is not required. For example: “I am praying the two farḍ rak'ahs of today's Fajr for Allah, facing the qiblah.”"),
    ]),
    dict(id="witr", title_bn="বিতর নামাজ", title_en="The Witr prayer", steps=[
        s("এশার পর তিন রাকাত, এক সালামে (হানাফি মাজহাব)।", "Three rak'ahs after Isha, with one salām (Hanafi)."),
        s("প্রথম দুই রাকাত সাধারণ নিয়মে পড়ে দ্বিতীয় রাকাতে বসে শুধু তাশাহহুদ পড়ে দাঁড়িয়ে যান।", "Pray the first two rak'ahs normally; at the sitting after the second, recite only the tashahhud and stand up."),
        s("তৃতীয় রাকাতে ফাতিহা ও সূরা পড়ার পর “আল্লাহু আকবার” বলে কান পর্যন্ত হাত তুলে আবার বাঁধুন এবং দোয়া কুনুত পড়ুন।", "In the third rak'ah, after al-Fātiḥah and a sūrah, say “Allāhu akbar”, raise the hands to the ears, fold them again and recite the Qunūt.", ["qunoot"]),
        s("তারপর রুকু, সিজদা ও শেষ বৈঠক করে সালাম ফেরান।", "Then bow, prostrate, sit for the final sitting and give salām."),
    ], notes=[s("দোয়া কুনুত মুখস্থ না থাকলে শিখে নেওয়া পর্যন্ত “রাব্বানা আতিনা…” পড়া যায়।", "Until the Qunūt is memorised, “Rabbanā ātinā…” may be recited instead.", ["rabbana-atina"])]),
    dict(id="sahu", title_bn="সিজদায়ে সাহু", title_en="Sajdah of forgetfulness (Sahw)", steps=[
        s("নামাজে ভুলে কোনো ওয়াজিব ছুটে গেলে বা দেরি হলে সিজদায়ে সাহু দিতে হয়।", "If a wājib is missed or delayed by mistake, the sajdah of forgetfulness is due."),
        s("শেষ বৈঠকে শুধু তাশাহহুদ পড়ে ডান দিকে এক সালাম ফেরান।", "In the final sitting, recite only the tashahhud and give one salām to the right."),
        s("তারপর “আল্লাহু আকবার” বলে দুটি সিজদা করুন।", "Then say “Allāhu akbar” and make two prostrations."),
        s("আবার বসে তাশাহহুদ, দরুদ ও দোয়া মাসুরা পড়ে দুই দিকে সালাম ফেরান।", "Sit again, recite the tashahhud, Durūd and Duʿā Ma'thūrah, and give salām to both sides."),
    ], notes=[s("কোনো ফরজ ছুটে গেলে সিজদায়ে সাহু যথেষ্ট নয় — নামাজ আবার পড়তে হবে।", "If a farḍ was missed, the sajdah of forgetfulness is not enough — repeat the prayer.")]),
    dict(id="forbidden", title_bn="যে সময় নামাজ পড়া নিষেধ", title_en="When prayer is not allowed", steps=[
        s("সূর্যোদয়ের সময় — সূর্য ওঠা শুরু হওয়া থেকে প্রায় ১৫–২০ মিনিট পর্যন্ত (সূর্য কিছুটা ওপরে না আসা পর্যন্ত)।", "At sunrise — until the sun has fully risen a little."),
        s("ঠিক দুপুরে — সূর্য মাথার ঠিক ওপরে থাকার সময়।", "At exact midday — when the sun is at its zenith."),
        s("সূর্যাস্তের সময় — সূর্য হলুদ হয়ে ডুবে যাওয়া পর্যন্ত (তবে সেদিনের আসর এখনো না পড়ে থাকলে তা তখনই পড়ে নিতে হবে)।", "At sunset — while the sun yellows and sets (though that day's Asr, if not yet prayed, must still be prayed)."),
    ], notes=[s("অ্যাপের নামাজের সময় পাতায় সূর্যোদয়ের সময় দেখে নিতে পারেন।", "See the sunrise time on the Prayer times page.")]),
]

# ---- verified corrections and additions (checked against quran.com, sunnah.com / hadith datasets, Hanafi sources;
# see tool/ibadat_fixes.json, tool/ibadat_additions.json, tool/ibadat_names99.json — each addition carries source_url)
_here = os.path.dirname(os.path.abspath(__file__))
_fix = json.load(open(os.path.join(_here, "ibadat_fixes.json"), encoding="utf-8"))
_add = json.load(open(os.path.join(_here, "ibadat_additions.json"), encoding="utf-8"))
_names = json.load(open(os.path.join(_here, "ibadat_names99.json"), encoding="utf-8"))
_by_id = {it["id"]: it for it in kalimas + salah + surahs + daily}
for _id, _ref in _fix["ref"].items():
    if _id in _by_id:
        _by_id[_id]["ref"] = _ref
for _id, (_bn, _en) in _fix["when"].items():
    _by_id[_id]["when_bn"], _by_id[_id]["when_en"] = _bn, _en
_rules_by_id = {r["id"]: r for r in rules}
for _id, (_bn, _en) in _fix["notes"].items():
    _rules_by_id[_id].setdefault("notes", []).append(dict(bn=_bn, en=_en))
daily += _add.get("daily", [])
morning_evening = _add.get("morning_evening", [])
names99 = _names

data = dict(
    version=1,
    meta=dict(
        madhab="hanafi",
        note_bn="নিয়মগুলো হানাফি মাজহাব অনুযায়ী, যা বাংলাদেশে প্রচলিত। আরবি উচ্চারণ বাংলা অক্ষরে হুবহু লেখা যায় না — সঠিক উচ্চারণ কারও কাছ থেকে শিখে নিন। কোনো বিষয়ে সন্দেহ হলে একজন আলেমের পরামর্শ নিন।",
        note_en="Rules follow the Hanafi school, as practised in Bangladesh. Arabic cannot be written exactly in other scripts — learn the correct pronunciation from someone who knows. When in doubt, ask a scholar.",
        review="Draft content written by an AI assistant: every Arabic text, transliteration, translation and ruling must be checked by a qualified alim before public release.",
        # Sign-off: set both once a qualified alim has checked everything (name as it should appear, ISO date
        # "YYYY-MM-DD"). While null, the app and the website say the content is awaiting review.
        reviewed_by=None,
        reviewed_on=None,
    ),
    kalimas=kalimas, salah_duas=salah, surahs=surahs, daily_duas=daily, morning_evening=morning_evening, names99=names99,
    dhikr=dhikr, sequences=sequences,
    rakats=rakats, rakat_kinds=kinds, rules=rules,
)

# sanity: unique ids, every link resolves
ids = [x["id"] for x in kalimas + salah + surahs + daily + morning_evening]
assert len(ids) == len(set(ids)), "duplicate id"
for rule in rules:
    for st in rule["steps"] + rule.get("notes", []):
        for l in st.get("links", []):
            assert l in ids, l
for seq in sequences:
    for st in seq["steps"]:
        assert st in [d["id"] for d in dhikr], st

out = json.dumps(data, ensure_ascii=False, indent=1)
for path in sys.argv[1:]:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w", encoding="utf-8").write(out + "\n")
print(f"{len(kalimas)} kalimas, {len(salah)} salah duas, {len(surahs)} surahs, {len(daily)} daily duas, {len(dhikr)} dhikr, {len(rules)} rule sections; {len(out)//1024} KB")
