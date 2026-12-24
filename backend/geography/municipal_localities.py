"""Verified municipal locality names, not a governorate-wide catch-all.

Each row represents one locality in the official municipal directory.
English names are explicitly recorded transliterations; they are not fuzzy
matches or a promise of exhaustive LocationIQ spellings. See
docs/member3/municipal-localities.md for sources and coverage.
"""

# (Arabic governorate, English aliases, official locality rows)
# Each locality row starts with its Arabic name, followed by exact variants.
MUNICIPAL_LOCALITIES = {
    "amman": ("العاصمة", ("amman", "capital", "al asimah", "al asimah governorate", "عمان"), (
        ("ماركا", "marka"),
        ("المدينة", "al madina", "al madinah"),
        ("بسمان", "basman"),
        ("النصر", "al nasr", "al naser"),
        ("اليرموك", "al yarmouk", "al yarmuk"),
        ("راس العين", "ras al ain", "ras al ayn"),
        ("بدر نزال", "badr nazzal", "bader nazzal"),
        ("زهران", "zahran"),
        ("العبدلي", "al abdali", "abdali"),
        ("طارق", "tariq", "tareq", "tabarbour", "طبربور"),
        ("القويسمة", "القويسمه", "al quwaysimah", "al qwaismeh", "al qwaysimah"),
        ("خريبة السوق", "khreibet al souq", "khuraybat al suq", "khreibet as souq"),
        ("المقابلين", "al muqabalayn", "al moqabalein", "al moqablen"),
        ("وادي السير", "wadi al seer", "wadi as sir", "wadi al sir"),
        ("بدر الجديدة", "بدر الجديده", "badr al jadidah", "bader al jadeedah"),
        ("صويلح", "sweileh", "suwaylih", "swaileh"),
        ("تلاع العلي", "tla al ali", "tlaa al ali", "tila al ali"),
        ("الجبيهة", "الجبيهه", "al jubaiha", "jubaiha", "al jubayhah", "jubeiha"),
        ("شفا بدران", "شفابدران", "shafa badran"),
        ("أبو نصير", "ابونصير", "abu nuseir", "abu nsair", "abu nusair"),
        ("أحد", "uhud", "ohod"),
        ("مرج الحمام", "marj al hamam", "marj al hammam"),
    )),
    "irbid": ("إربد", ("irbid",), (
        ("فوعرا", "fouara", "fuara", "fawara", "foara"),
        ("بيت راس", "beit ras", "bayt ras", "beit rass"),
        ("كفر جايز", "كفرجايز", "kafr jayiz", "kafr jayez", "kufr jayez", "kafr jaiz", "kufr jayiz"),
        ("حكما", "hakama", "hakma", "hikma"),
        ("مرو", "maru", "marw", "maro"),
        ("علعال", "alal", "al aal"),
        ("المغير", "al mughayyir", "al mughayir", "al mugheir", "mughayyir"),
        ("سال", "sal", "saal"),
        ("بشرى", "bushra", "boshra"),
        ("حوارة", "حواره", "hawara", "huwwara", "huwara", "howara"),
        ("الصريح", "al sariih", "al sarih", "as sarih", "sarih"),
        ("إيدون", "aydoun", "aydun", "aidoun", "aidun", "aidoon", "idoun", "edoun", "eidun"),
        ("الحصن", "al husn", "al hosn", "husn", "hosn"),
        ("النعيمة", "النعيمه", "al nuaymah", "an nuaymah", "al naimeh", "al nuaimah", "naimeh"),
        ("كتم", "kitim", "katim", "kutum", "kittim"),
        # Additional named city areas from Greater Irbid Municipality.
        ("البارحة", "البارحه", "al bariha", "al bareha"),
        ("الهاشمية", "الهاشميه", "al hashimiyah", "al hashemiyah"),
        ("المنارة", "المناره", "al manarah", "al manara"),
        ("الروضة", "الروضه", "al rawdah", "al rawda"),
        ("النزهة", "النزهه", "al nuzha", "al nuzhah"),
        ("النصر", "al nasr", "al naser"),
        ("الرابية", "الرابيه", "al rabiyah", "al rabieh"),
        ("حور", "hur", "hour", "hawr"),
    )),
    "salt": ("البلقاء", ("balqa", "al balqa", "balqa'"), (
        ("يرقا", "yarqa", "yarga"),
        ("عيرا", "ira", "ayra"),
        ("زي", "zei", "zayy", "zay"),
        ("علان", "allan", "allaan"),
        ("الرميمين", "al rumeimin", "al rumaymin", "ar rumaymin"),
        ("أم جوزه", "أم جوزة", "umm jawzah", "umm jozeh", "umm jouza"),
        ("وادي الحور", "wadi al hur", "wadi al hoor"),
        ("اليزيدية", "اليزيديه", "al yazidiyah", "al yazeedieh"),
    )),
    "madaba": ("مادبا", ("madaba", "مأدبا"), (
        ("الفيصلية", "الفيصليه", "al faysaliyah", "al faisaliyah", "al faysalieh"),
        ("جرينة الشوابكة", "juraynah al shawabikah", "jureina al shawabkeh", "jreineh al shawabkeh", "جرينة", "juraynah", "jureina", "jreineh"),
        ("غرناطة", "غرناطه", "gharnatah", "gharnata"),
        ("العريش", "al arish"),
        ("ماعين", "ما عين", "ma in", "main", "maain"),
        ("المريجات", "al murayjat", "al mureijat"),
        ("الحوية", "الحويه", "al huwayyah", "al huwiyah", "al hawiyah"),
    )),
    "mafraq": ("المفرق", ("mafraq", "al mafraq"), (
        ("أم النعام الشرقية", "umm al niam al sharqiyah", "umm al naam al sharqiyah", "umm al ni am ash sharqiyah"),
        ("إيدون بني حسن", "aydoun bani hasan", "aydun bani hasan", "aidun bani hasan", "aydoun bani hassan"),
        ("ثغرة الجب", "thaghrat al jubb", "thaghrat al jub"),
        ("أم النعام الغربية", "umm al niam al gharbiyah", "umm al naam al gharbiyah", "umm al ni am al gharbiyah"),
        ("الغدير الأبيض", "al ghadir al abyad", "al ghadeer al abyad"),
    )),
    "jerash": ("جرش", ("jerash", "jarash"), (
        ("سوف", "souf", "suf"),
        ("الكفيرء", "الكفيرة", "الكفير", "al kufayr", "al kufair", "al kufayrah", "kufayr"),
    )),
    "ajloun": ("عجلون", ("ajloun", "ajlun"), (
        ("عنجرة", "عنجره", "anjara", "anjarah"),
        ("عين جنا", "عين جنة", "ain janna", "ayn janna", "ain jana"),
        ("الروابي", "al rawabi", "ar rawabi"),
        ("الصفا", "al safa", "as safa"),
    )),
    "karak": ("الكرك", ("karak", "al karak"), (
        ("بذان", "badhan", "bithan"),
        ("بردى", "barda", "barada"),
        ("العدنانية", "العدنانيه", "al ad naniyah", "al adnaniyah"),
        ("منشية أبو حمور", "manshiyat abu hammur", "manshiyet abu hamour"),
        ("أدر", "ader", "adr", "adar"),
        ("الجديدة", "الجديده", "al jadidah", "al jadeedah"),
        ("زيد بن حارثة", "زيد بن حارثه", "zayd bin haritha", "zaid bin haritha"),
        ("الشهابية", "الشهابيه", "al shahabiyah", "ash shahabiyah"),
        ("الثنية", "الثنيه", "al thaniyah", "ath thaniyah", "al thniyeh"),
        ("وادي الكرك", "wadi al karak", "wadi karak"),
    )),
    "tafilah": ("الطفيلة", ("tafilah", "tafila", "at tafilah", "at tafila", "tafeileh"), (
        ("عين البيضاء", "ain al bayda", "ayn al bayda", "ain al baida"),
        ("العيص", "al ais", "al is", "al ays"),
        ("الحسين", "al husayn", "al hussein"),
        ("رويم", "ruwaym", "ruwaim"),
        ("صنفحة", "صنفحه", "sanfahah", "sanfaha"),
        ("عرفة", "عرفه", "arafah", "arafa"),
        ("عيمة", "عيمه", "aymah", "aima", "ayma"),
    )),
    # The ministry lists only the city itself for these two municipalities.
    "zarqa": ("الزرقاء", ("zarqa", "az zarqa", "al zarqa"), ()),
    "maan": ("معان", ("maan", "ma an"), ()),
    # City neighborhoods confirmed by ASEZA, not the entire special zone.
    "aqaba": ("العقبة", ("aqaba", "al aqaba"), (
        ("حي العالمية", "حي العالميه", "hayy al alamiyah", "hay al alamiyah"),
        ("حي الشعبية", "حي الشعبيه", "hayy al shabiyah", "hay al shabiyah"),
        ("حي المحدود", "hayy al mahdud", "hay al mahdud"),
        ("حي الرمال", "hayy al rimal", "hay al rimal"),
    )),
}


def governorate_city_ids(state, normalize):
    """Return registered city IDs associated with a recognized state label."""
    if not isinstance(state, str):
        return set()
    governorate = normalize(state)
    matches = set()
    for city_id, (arabic_state, state_aliases, _) in MUNICIPAL_LOCALITIES.items():
        state_names = {
            normalize(v)
            for alias in (arabic_state, *state_aliases)
            for v in (alias, f"{alias} governorate", f"governorate of {alias}",
                      f"محافظة {alias}")
        }
        if governorate in state_names:
            matches.add(city_id)
    return matches


def locality_city_ids(locality, state, normalize):
    """Exact name plus exact governorate, never governorate alone."""
    if not isinstance(locality, str):
        return set()
    name = normalize(locality)
    return {
        city_id for city_id in governorate_city_ids(state, normalize)
        if any(name == normalize(alias)
               for row in MUNICIPAL_LOCALITIES[city_id][2] for alias in row)
    }
