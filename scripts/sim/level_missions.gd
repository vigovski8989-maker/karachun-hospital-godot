class_name LevelMissions
extends RefCounted

# Progressive in-level missions, hospital problems, Polaroid Inbox («Входящие ✉»),
# and staged room/department unlocks across all 12 campaign levels.

const STARTER_ROOMS := [
	"reception", "gp", "pharmacy", "toilet", "staffroom", "accounting", "research",
]

# Each of the 12 levels (0..11) has a 3-stage campaign progression chain.
# Completing each stage unlocks new rooms & specialized departments on that level.
const LEVEL_ARCS := [
	# Level 1 (0): Городок Тихие Пруды
	[
		{
			"title": "Открытие сельской амбулатории",
			"role": "receptionist", "sender": "Вероника Талонова", "rank": "Заведующая приёмной",
			"quote": "Люди стоят у крыльца с термосами и спрашивают, где тут вообще лечат! Давайте запустим регистратуру, кабинет терапевта и аптеку и поставим на ноги первых двух пациентов.",
			"metric": "starter_and_cured", "target": 2,
			"task": "Построить Регистратуру, Терапевта, Аптеку и вылечить 2 пациентов",
			"cash": 2500, "rep": 12, "morale": true,
			"unlock": ["lab", "ward"],
		},
		{
			"title": "Эпидемия затяжной зевоты",
			"role": "nurse", "sender": "Елена Перевязкина", "rank": "Старшая медсестра",
			"quote": "В холле сонное царство и жалобы на ворчливую печень! Одними микстурами тут не обойтись — развернём Палату и доведём счёт вылеченных до 6 человек.",
			"metric": "ward_and_cured", "target": 6,
			"task": "Построить Палату и вылечить 6 пациентов",
			"cash": 3500, "rep": 15, "morale": true,
			"unlock": ["diag", "psych"],
		},
		{
			"title": "Дачники с надутыми головами",
			"role": "doctor", "sender": "Аркадий Стетоскопов", "rank": "Старший консультант",
			"quote": "После выходных к нам потянулись пациенты с шароголовостью и резиновыми вывихами! Доведите число исцелённых до 12 — и Минздрав разрешит тяжёлую аппаратуру и травмпункт.",
			"metric": "cured", "target": 12,
			"task": "Довести число вылеченных пациентов до 12",
			"cash": 4500, "rep": 18, "morale": true,
			"unlock": ["pump", "trauma"],
		},
	],
	# Level 2 (1): Сонные Холмы
	[
		{
			"title": "Приём в Сонных Холмах",
			"role": "doctor", "sender": "Илья Пульсов", "rank": "Врач-специалист",
			"quote": "Горный воздух усыпляет даже очередь! Запустим приём первых 4 пациентов без сбоев — и получим допуск к стационару, диагностике и обучению кадров.",
			"metric": "cured", "target": 4,
			"task": "Вылечить первых 4 пациентов клиники",
			"cash": 2800, "rep": 12, "morale": true,
			"unlock": ["lab", "ward", "diag", "library", "classroom"],
		},
		{
			"title": "Эхо в коридорах",
			"role": "nurse", "sender": "Софья Ромашкова", "rank": "Главная сестра",
			"quote": "Пациенты спорят с собственным эхом и чихают мыльными пузырями! Вылечите 10 больных — нам откроют Психиатрию и Насосную.",
			"metric": "cured", "target": 10,
			"task": "Вылечить 10 пациентов и наладить диагностику",
			"cash": 3800, "rep": 15, "morale": true,
			"unlock": ["psych", "pump"],
		},
		{
			"title": "Барабанный ритм сердца",
			"role": "doctor", "sender": "Константин Кардионов", "rank": "Старший консультант",
			"quote": "Из посёлка идут больные с гулким барабанным пульсом. Вылечите 16 человек — откроем профильную Кардиологию и Травматологию!",
			"metric": "cured", "target": 16,
			"task": "Вылечить 16 пациентов для открытия Кардиологии",
			"cash": 5000, "rep": 20, "morale": true,
			"unlock": ["cardio", "trauma"],
		},
	],
	# Level 3 (2): Бульбашки-на-Волне
	[
		{
			"title": "Курортный переполох",
			"role": "receptionist", "sender": "Марина Справкина", "rank": "Старший администратор",
			"quote": "Отдыхающие наглотались лимонада с газировкой в крови! Примем первых 5 курортников, чтобы открыть стационар, лаборатории и учебный блок.",
			"metric": "cured", "target": 5,
			"task": "Вылечить 5 пациентов на старте сезона",
			"cash": 3200, "rep": 12, "morale": true,
			"unlock": ["diag", "lab", "ward", "library", "classroom"],
		},
		{
			"title": "Подъезд для скорой помощи",
			"role": "doctor", "sender": "Павел Скальпелев", "rank": "Врач-специалист",
			"quote": "На набережной скользкая плитка — скоро пойдут вызовы скорой! Вылечите 11 больных, чтобы открыть Приёмное отделение, Травматологию, Акустику и Эпидемиологию.",
			"metric": "cured", "target": 11,
			"task": "Вылечить 11 пациентов для запуска экстренной службы",
			"cash": 4500, "rep": 16, "morale": true,
			"unlock": ["intake", "dispatch", "trauma", "psych", "pump", "acoustics", "epidemiology"],
		},
		{
			"title": "Большая хирургия побережья",
			"role": "doctor", "sender": "Дмитрий Ланцетов", "rank": "Старший консультант",
			"quote": "Пациентам с желейным позвоночником требуется настоящая операционная и пост реанимации. Доведите счёт спасённых до 18!",
			"metric": "cured", "target": 18,
			"task": "Вылечить 18 пациентов для открытия Хирургии и Реанимации",
			"cash": 6000, "rep": 20, "morale": true,
			"unlock": ["surgery", "cardio", "icu", "chief"],
		},
	],
	# Level 4 (3): Весёлый Город
	[
		{
			"title": "После городского карнавала",
			"role": "orderly", "sender": "Егор Крепышов", "rank": "Старший санитар",
			"quote": "Весь город гулял три дня, а теперь штурмует нашу регистратуру! Вылечите 5 пациентов, чтобы развернуть палаты, анализы и кабинет акустики.",
			"metric": "cured", "target": 5,
			"task": "Вылечить первых 5 пациентов после праздника",
			"cash": 3500, "rep": 14, "morale": true,
			"unlock": ["ward", "lab", "diag", "acoustics", "library", "classroom"],
		},
		{
			"title": "Запутанные мысли и тикающая икота",
			"role": "nurse", "sender": "Ольга Капельницына", "rank": "Старшая медсестра",
			"quote": "У фокусников завязался узел мыслей, а часовщики икают по расписанию! Вылечите 13 больных — откроем Приёмное скорой, Кардиологию и Психиатрию.",
			"metric": "cured", "target": 13,
			"task": "Вылечить 13 пациентов",
			"cash": 4800, "rep": 16, "morale": true,
			"unlock": ["intake", "psych", "pump", "cardio", "trauma", "epidemiology"],
		},
		{
			"title": "Нейрохирургический прорыв",
			"role": "doctor", "sender": "Виктор Диагнозов", "rank": "Старший консультант",
			"quote": "Пора открывать флагманский оперблок! Доведите число вылеченных до 22 — Минздрав подпишет лицензию на Хирургию, Нейрохирургию и Реанимацию.",
			"metric": "cured", "target": 22,
			"task": "Вылечить 22 пациента для открытия Нейрохирургии",
			"cash": 6500, "rep": 22, "morale": true,
			"unlock": ["surgery", "neurosurgery", "icu", "chief"],
		},
	],
	# Level 5 (4): Научный городок
	[
		{
			"title": "Кампус просит помощи",
			"role": "doctor", "sender": "Роман Рентгенов", "rank": "Врач-специалист",
			"quote": "Студенты ставят опыты на себе и светятся в темноте! Запустим исследовательский и палатный контур — вылечите первых 6 пациентов.",
			"metric": "cured", "target": 6,
			"task": "Вылечить 6 пациентов кампуса",
			"cash": 4000, "rep": 14, "morale": true,
			"unlock": ["lab", "diag", "ward", "psych", "sync", "library", "classroom"],
		},
		{
			"title": "Пятнистые лаборанты",
			"role": "nurse", "sender": "Дарья Микстурова", "rank": "Старшая медсестра",
			"quote": "Из института физики идут больные в полоску и крапинку! Вылечите 14 человек — откроем Рентген, Дерматологию и экстренный приём.",
			"metric": "cured", "target": 14,
			"task": "Вылечить 14 пациентов для открытия Дерматологии и Рентгена",
			"cash": 5500, "rep": 18, "morale": true,
			"unlock": ["xray", "derma", "pump", "cardio", "intake", "trauma", "acoustics", "epidemiology"],
		},
		{
			"title": "Высокая генетика",
			"role": "doctor", "sender": "Лев Анатомиев", "rank": "Старший консультант",
			"quote": "Научный совет готов передать нам хирургический корпус и допуск к Генетике (после исследования в лаборатории). Доведите вылеченных до 24!",
			"metric": "cured", "target": 24,
			"task": "Вылечить 24 пациента для открытия Хирургии и Генетики",
			"cash": 7000, "rep": 22, "morale": true,
			"unlock": ["surgery", "neurosurgery", "icu", "genetics", "morgue", "chief"],
		},
	],
	# Level 6 (5): Скорая помощь
	[
		{
			"title": "Экстренная мобилизация",
			"role": "nurse", "sender": "Татьяна Бинтова", "rank": "Главная сестра",
			"quote": "Трасса перегружена — сирены не смолкают! Вылечите первых 6 больных, чтобы немедленно развернуть Приёмное скорой, Травматологию и Реанимацию.",
			"metric": "cured", "target": 6,
			"task": "Вылечить 6 пациентов для запуска экстренного крыла",
			"cash": 4200, "rep": 15, "morale": true,
			"unlock": ["intake", "trauma", "ward", "lab", "diag", "icu", "library", "classroom"],
		},
		{
			"title": "Сдутые пациенты и выцветание",
			"role": "doctor", "sender": "Сергей Рецептов", "rank": "Врач-специалист",
			"quote": "Поток растёт: нужны лучевая диагностика, кардиология и синхронизация! Доведите число вылеченных до 16.",
			"metric": "cured", "target": 16,
			"task": "Вылечить 16 пациентов",
			"cash": 5800, "rep": 18, "morale": true,
			"unlock": ["xray", "psych", "pump", "cardio", "derma", "sync", "colors", "acoustics", "epidemiology"],
		},
		{
			"title": "Трансплантология и VIP-приём",
			"role": "doctor", "sender": "Борис Скальпелев", "rank": "Старший консультант",
			"quote": "Время открыть высшую лигу медицины: Хирургию, Платный приём и исследуемые отделения Надувочной и Трансплантации! Цель — 26 вылеченных.",
			"metric": "cured", "target": 26,
			"task": "Вылечить 26 пациентов для полного открытия клиники",
			"cash": 7500, "rep": 24, "morale": true,
			"unlock": ["surgery", "neurosurgery", "inflate", "transplant", "genetics", "paygp", "chief", "morgue", "crematorium"],
		},
	],
	# Level 7 (6): Карантин
	[
		{
			"title": "Санитарный кордон",
			"role": "orderly", "sender": "Максим Заслонов", "rank": "Шеф порядка",
			"quote": "В округе чихают на каждом углу! Примем и вылечим первых 7 больных, чтобы открыть Эпидемиологию, Лабораторию и Палаты.",
			"metric": "cured", "target": 7,
			"task": "Вылечить 7 пациентов в условиях карантина",
			"cash": 4500, "rep": 15, "morale": true,
			"unlock": ["epidemiology", "lab", "ward", "diag", "psych", "library", "classroom"],
		},
		{
			"title": "Статический разряд",
			"role": "handyman", "sender": "Геннадий Лампочкин", "rank": "Старший техник",
			"quote": "От наэлектризованных причёсок пациентов искрят дверные ручки! Вылечите 17 человек — откроем Рентген, Кардиологию, Приёмное и Дерматологию.",
			"metric": "cured", "target": 17,
			"task": "Вылечить 17 пациентов",
			"cash": 6200, "rep": 18, "morale": true,
			"unlock": ["intake", "trauma", "xray", "derma", "pump", "cardio", "sync", "acoustics", "icu", "colors"],
		},
		{
			"title": "Электротерапия и спецкорпус",
			"role": "doctor", "sender": "Григорий Терапевтов", "rank": "Старший консультант",
			"quote": "Снимем карантинную блокаду! Вылечите 28 больных — откроются Операционные, Электротерапия, Трансплантация и Платный приём.",
			"metric": "cured", "target": 28,
			"task": "Вылечить 28 пациентов для открытия спецотделений",
			"cash": 8000, "rep": 24, "morale": true,
			"unlock": ["surgery", "neurosurgery", "electro", "inflate", "genetics", "transplant", "paygp", "chief", "morgue", "crematorium"],
		},
	],
	# Level 8 (7): Звёздная клиника
	[
		{
			"title": "Красная дорожка у входа",
			"role": "receptionist", "sender": "Виктория Улыбкина", "rank": "Заведующая приёмной",
			"quote": "К нам едут телезвёзды и блогеры с селфи-синдромом! Вылечите первых 7 гостей — откроем Платный приём, Палаты и Психиатрию.",
			"metric": "cured", "target": 7,
			"task": "Вылечить 7 пациентов Звёздной клиники",
			"cash": 4800, "rep": 16, "morale": true,
			"unlock": ["paygp", "ward", "lab", "diag", "psych", "library", "classroom"],
		},
		{
			"title": "Капризы знаменитостей",
			"role": "nurse", "sender": "Ксения Витаминова", "rank": "Главная сестра",
			"quote": "Знаменитости требуют идеального цвета лица и бархатного голоса! Вылечите 18 человек — откроем Дерматологию, Цветовосстановление, Акустику и Кардиологию.",
			"metric": "cured", "target": 18,
			"task": "Вылечить 18 пациентов",
			"cash": 6500, "rep": 20, "morale": true,
			"unlock": ["cardio", "derma", "xray", "pump", "intake", "trauma", "colors", "sync", "acoustics", "icu", "epidemiology"],
		},
		{
			"title": "Перезагрузка эстрады",
			"role": "doctor", "sender": "Валентин Консилиумов", "rank": "Старший консультант",
			"quote": "У продюсеров синий экран в глазах! Доведите число вылеченных до 30 — разблокируем Перезагрузку, Хирургию, Нейрохирургию и Трансплантацию.",
			"metric": "cured", "target": 30,
			"task": "Вылечить 30 пациентов для открытия элитных отделений",
			"cash": 8500, "rep": 25, "morale": true,
			"unlock": ["surgery", "neurosurgery", "reboot", "electro", "inflate", "genetics", "transplant", "chief", "morgue", "crematorium"],
		},
	],
	# Level 9 (8): Сейсмоград
	[
		{
			"title": "Устойчивый фундамент",
			"role": "handyman", "sender": "Фёдор Гайкин", "rank": "Главный инженер",
			"quote": "Земля под ногами иногда подрагивает, но панике тут не место! Вылечите первых 8 пациентов — откроем экстренный приём, травмпункт и палаты.",
			"metric": "cured", "target": 8,
			"task": "Вылечить 8 пациентов Сейсмограда",
			"cash": 5000, "rep": 16, "morale": true,
			"unlock": ["intake", "trauma", "ward", "lab", "diag", "icu", "library", "classroom"],
		},
		{
			"title": "Проверка на прочность",
			"role": "doctor", "sender": "Алексей Наркозов", "rank": "Врач-специалист",
			"quote": "После подземных толчков у горожан влюблённое сердце и гурманский желудок! Вылечите 20 больных — развернём Кардиологию, Рентген и Платный приём.",
			"metric": "cured", "target": 20,
			"task": "Вылечить 20 пациентов",
			"cash": 7000, "rep": 20, "morale": true,
			"unlock": ["xray", "pump", "psych", "cardio", "derma", "paygp", "sync", "colors", "acoustics", "epidemiology"],
		},
		{
			"title": "Антисейсмический медцентр",
			"role": "doctor", "sender": "Николай Фонендоскопов", "rank": "Старший консультант",
			"quote": "Докажите, что наша клиника выдержит любую стихию! Вылечите 32 пациента, чтобы открыть весь высокотехнологичный хирургический комплекс.",
			"metric": "cured", "target": 32,
			"task": "Вылечить 32 пациента",
			"cash": 9000, "rep": 25, "morale": true,
			"unlock": ["surgery", "neurosurgery", "electro", "reboot", "inflate", "genetics", "transplant", "chief", "morgue", "crematorium"],
		},
	],
	# Level 10 (9): Мегаполис
	[
		{
			"title": "Час пик в Мегаполисе",
			"role": "receptionist", "sender": "Екатерина Карточкина", "rank": "Заведующая приёмной",
			"quote": "Мегаполис никогда не спит, и очередь у входа — как на центральном вокзале! Вылечите 8 пациентов, чтобы открыть стационар, скорую и учебный центр.",
			"metric": "cured", "target": 8,
			"task": "Вылечить 8 пациентов в ритме мегаполиса",
			"cash": 5500, "rep": 16, "morale": true,
			"unlock": ["paygp", "intake", "trauma", "ward", "lab", "diag", "library", "classroom"],
		},
		{
			"title": "Синдром большого города",
			"role": "nurse", "sender": "Полина Капельницына", "rank": "Главная сестра",
			"quote": "Офисные работники выгорают целыми этажами! Доведите счёт вылеченных до 22 — откроем Психиатрию, Кардиологию, Рентген и Реанимацию.",
			"metric": "cured", "target": 22,
			"task": "Вылечить 22 пациента",
			"cash": 7500, "rep": 22, "morale": true,
			"unlock": ["xray", "cardio", "psych", "pump", "derma", "icu", "sync", "colors", "acoustics", "epidemiology"],
		},
		{
			"title": "Флагман делового квартала",
			"role": "doctor", "sender": "Станислав Пульсов", "rank": "Старший консультант",
			"quote": "Вылечите 35 пациентов — и мэрия передаст нам все лицензии на Нейрохирургию, Генетику, Перезагрузку и Трансплантологию!",
			"metric": "cured", "target": 35,
			"task": "Вылечить 35 пациентов",
			"cash": 9500, "rep": 26, "morale": true,
			"unlock": ["surgery", "neurosurgery", "genetics", "reboot", "electro", "inflate", "transplant", "chief", "morgue", "crematorium"],
		},
	],
	# Level 11 (10): Остров смеха
	[
		{
			"title": "Неконтролируемый хохот",
			"role": "doctor", "sender": "Михаил Градусов", "rank": "Врач-специалист",
			"quote": "На курорте смеются даже в очереди на укол! Вылечите 9 пациентов — откроем Психиатрию, Акустику, Палаты и Платный приём.",
			"metric": "cured", "target": 9,
			"task": "Вылечить первых 9 пациентов Острова смеха",
			"cash": 5800, "rep": 18, "morale": true,
			"unlock": ["psych", "acoustics", "ward", "lab", "diag", "paygp", "library", "classroom"],
		},
		{
			"title": "Яркие краски тропиков",
			"role": "nurse", "sender": "Наталья Сиропова", "rank": "Главная сестра",
			"quote": "Туристы теряют цвета на солнце и ловят тропические чихи! Вылечите 24 больных — откроем Цветовосстановление, Скорую, Кардиологию и Рентген.",
			"metric": "cured", "target": 24,
			"task": "Вылечить 24 пациента",
			"cash": 8000, "rep": 22, "morale": true,
			"unlock": ["intake", "trauma", "pump", "inflate", "colors", "sync", "cardio", "derma", "xray", "icu", "epidemiology"],
		},
		{
			"title": "Курорт мирового класса",
			"role": "doctor", "sender": "Георгий Ланцетов", "rank": "Старший консультант",
			"quote": "Доведите число вылеченных до 38 — и весь хирургический и научный арсенал острова перейдёт под ваше начало!",
			"metric": "cured", "target": 38,
			"task": "Вылечить 38 пациентов",
			"cash": 10500, "rep": 28, "morale": true,
			"unlock": ["surgery", "neurosurgery", "reboot", "electro", "genetics", "transplant", "chief", "morgue", "crematorium"],
		},
	],
	# Level 12 (11): Столица Карачуна
	[
		{
			"title": "Столичный приёмный день",
			"role": "receptionist", "sender": "Алёна Талонова", "rank": "Заведующая приёмной",
			"quote": "На нас смотрит вся страна и лично министр здравоохранения! Вылечите первых 10 пациентов столицы — откроем экстренный и стационарный блоки.",
			"metric": "cured", "target": 10,
			"task": "Вылечить 10 пациентов Центральной клиники",
			"cash": 6500, "rep": 18, "morale": true,
			"unlock": ["paygp", "intake", "trauma", "ward", "lab", "diag", "icu", "library", "classroom"],
		},
		{
			"title": "Консилиум министерства",
			"role": "doctor", "sender": "Аркадий Стетоскопов", "rank": "Старший консультант",
			"quote": "Поток сложнейших диагнозов растёт с каждым часом. Вылечите 26 больных — мы развернём все диагностические, кардиологические и профильные службы!",
			"metric": "cured", "target": 26,
			"task": "Вылечить 26 пациентов",
			"cash": 9000, "rep": 24, "morale": true,
			"unlock": ["xray", "cardio", "psych", "pump", "derma", "sync", "colors", "acoustics", "epidemiology", "chief"],
		},
		{
			"title": "Гордость Карачуна",
			"role": "doctor", "sender": "Виктор Пульсов", "rank": "Главный хирург республики",
			"quote": "Финальный рубеж! Вылечите 42 пациента, чтобы открыть все столичные операционные, Нейрохирургию, Перезагрузку и Трансплантологию!",
			"metric": "cured", "target": 42,
			"task": "Вылечить 42 пациента для полного триумфа медицины",
			"cash": 12000, "rep": 30, "morale": true,
			"unlock": ["surgery", "neurosurgery", "transplant", "reboot", "electro", "genetics", "inflate", "morgue", "crematorium"],
		},
	],
]

static func is_enabled(sim) -> bool:
	if sim == null or sim.S.is_empty(): return false
	if bool(sim.S.get("sandbox", false)) or sim.S.has("challenge"): return false
	var st = sim.S.get("missions_v1")
	return st is Dictionary and bool(st.get("on", false))

static func enable(sim) -> void:
	if sim == null or sim.S.is_empty(): return
	if bool(sim.S.get("sandbox", false)) or sim.S.has("challenge"): return
	var unl := {}
	for k in STARTER_ROOMS:
		unl[k] = 1
	sim.S.missions_v1 = {
		"on": true,
		"stage": 0,
		"unl_rooms": unl,
		"inbox": [],
		"archive": [],
		"seq": 1,
		"next_prob_day": 5,
	}
	_deliver_story_stage(sim, 0, false)

static func state(sim) -> Dictionary:
	var st = sim.S.get("missions_v1")
	return st if st is Dictionary else {}

static func is_room_locked(sim, room_key: String) -> bool:
	if not is_enabled(sim): return false
	var st: Dictionary = state(sim)
	if int(st.get("stage", 0)) >= 3: return false
	if STARTER_ROOMS.has(room_key) or room_key == "intake_doctor": return false
	var unl: Dictionary = st.get("unl_rooms", {})
	return not bool(unl.get(room_key, false))

static func unlock_stage_for_room(sim, room_key: String) -> Dictionary:
	var lv: int = clampi(int(sim.S.get("lv", 0)), 0, LEVEL_ARCS.size() - 1)
	var arc: Array = LEVEL_ARCS[lv]
	for idx in arc.size():
		var step_def: Dictionary = arc[idx]
		var ul: Array = step_def.get("unlock", [])
		if ul.has(room_key):
			return {"stage_num": idx + 1, "title": str(step_def.get("title", "Миссия этапа"))}
	return {"stage_num": 3, "title": "Финальный этап клиники"}

static func unread_count(sim) -> int:
	if not is_enabled(sim): return 0
	var st: Dictionary = state(sim)
	var cnt: int = 0
	for item in st.get("inbox", []):
		if not bool(item.get("seen", false)) or str(item.get("status", "")) == "pending_accept":
			cnt += 1
	return cnt

static func active_inbox_count(sim) -> int:
	if not is_enabled(sim): return 0
	var st: Dictionary = state(sim)
	var arr: Array = st.get("inbox", [])
	return arr.size()

static func mark_all_seen(sim) -> void:
	if not is_enabled(sim): return
	var st: Dictionary = state(sim)
	for item in st.get("inbox", []):
		item.seen = true

static func attractiveness_pct(sim) -> int:
	if sim == null or sim.S.is_empty(): return 50
	var score: float = 42.0
	for it in sim.S.items:
		var tp: String = str(it.get("type", ""))
		if tp == "plant":
			if float(it.get("water", 100.0)) >= 30.0:
				score += 7.5
		elif tp == "bench":
			score += 4.5
		else:
			score += 3.5
	for r in sim.S.rooms:
		if r.get("par"): continue
		score += float(int(r.get("tier", 0))) * 5.0
		if r.type == "toilet" and bool(r.get("dirty", false)):
			score -= 12.0
	score -= float(sim.S.litter.size()) * 6.5
	return clampi(roundi(score), 5, 100)

static func avg_machine_cond(sim) -> int:
	var sum_c: float = 0.0
	var cnt: int = 0
	for r in sim.S.rooms:
		if r.get("par"): continue
		if sim.drm(r.type).get("machine"):
			sum_c += float(r.get("cond", 100.0))
			cnt += 1
	if cnt == 0:
		return 100
	return clampi(roundi(sum_c / float(cnt)), 0, 100)

static func owned_lots_count(sim) -> int:
	var n: int = 0
	for l in sim.S.get("lots", []):
		if bool(l.get("own", false)):
			n += 1
	return n

static func unowned_lots_count(sim) -> int:
	var n: int = 0
	for l in sim.S.get("lots", []):
		if not bool(l.get("own", false)):
			n += 1
	return n

static func skilled_staff_count(sim, min_sk := 65) -> int:
	var n: int = 0
	for s in sim.S.staff:
		if int(s.get("skill", 0)) >= min_sk:
			n += 1
	return n

static func _deliver_story_stage(sim, stage_idx: int, notify := true) -> void:
	var st: Dictionary = state(sim)
	var lv: int = clampi(int(sim.S.get("lv", 0)), 0, LEVEL_ARCS.size() - 1)
	var arc: Array = LEVEL_ARCS[lv]
	if stage_idx < 0 or stage_idx >= arc.size():
		st.stage = 3
		for rk in sim.L().rooms:
			st.unl_rooms[str(rk)] = 1
		return
	var def: Dictionary = arc[stage_idx]
	var lid: int = int(st.get("seq", 1))
	st.seq = lid + 1
	var level_rooms: Array = sim.L().rooms
	var unlock_filtered: Array = []
	for rk in def.get("unlock", []):
		var rks: String = str(rk)
		if level_rooms.has(rks) and not bool(st.unl_rooms.get(rks, false)):
			unlock_filtered.append(rks)
	var letter := {
		"id": lid,
		"kind": "story",
		"stage_idx": stage_idx,
		"header": "Этап %d/3 · %s" % [stage_idx + 1, str(def.title)],
		"title": str(def.title),
		"role": str(def.role),
		"sender": str(def.sender),
		"rank": str(def.rank),
		"quote": str(def.quote),
		"task": str(def.task),
		"metric": str(def.metric),
		"base_val": 0,
		"progress": 0,
		"target": int(def.target),
		"unit": "",
		"due_day": -1,
		"status": "active",
		"seen": false,
		"cash": int(def.cash),
		"rep": int(def.rep),
		"morale": bool(def.get("morale", true)),
		"rp": int(def.get("rp", 0)),
		"unlock_rooms": unlock_filtered,
	}
	_refresh_letter_progress(sim, letter)
	var inbox: Array = st.get("inbox", [])
	inbox.push_front(letter)
	st.inbox = inbox
	if notify:
		sim.msg("✉ Входящие: «%s» — выполните задачу, чтобы открыть новые кабинеты!" % str(def.title), true, "inbox")
		sim.snd("pa_chime")

static func _pick_sender_for_role(sim, preferred_role: String) -> Dictionary:
	for s in sim.S.staff:
		if str(s.get("type", "")) == preferred_role:
			return {
				"role": preferred_role,
				"sender": str(s.get("name", "")),
				"rank": StaffProfiles.rank_title(s, preferred_role),
			}
	var fallback := {
		"orderly": ["Денис Спокойнов", "Младший санитар"],
		"handyman": ["Семён Трубкин", "Слесарь-завхоз"],
		"nurse": ["Надежда Ваткина", "Постовая медсестра"],
		"receptionist": ["Кристина Окошкина", "Старший администратор"],
		"doctor": ["Павел Градусов", "Врач-специалист"],
	}
	var pair: Array = fallback.get(preferred_role, fallback["doctor"])
	return {"role": preferred_role, "sender": str(pair[0]), "rank": str(pair[1])}

static func maybe_spawn_problem(sim) -> void:
	if not is_enabled(sim): return
	var st: Dictionary = state(sim)
	var day: int = int(sim.S.get("day", 0))
	if day < int(st.get("next_prob_day", 5)): return
	var inbox: Array = st.get("inbox", [])
	# Keep at most 2 optional problem letters in Inbox at once so it never clutters.
	var opt_cnt: int = 0
	var existing_metrics := {}
	for it in inbox:
		existing_metrics[str(it.get("metric", ""))] = true
		if str(it.get("kind", "")) == "problem":
			opt_cnt += 1
	if opt_cnt >= 2:
		st.next_prob_day = day + 8
		return
	st.next_prob_day = day + 15 + (absi(hash("prob_cd:%d:%d" % [int(sim.S.lv), day])) % 7)

	var candidates: Array = []
	if not existing_metrics.has("attractiveness") and attractiveness_pct(sim) < 72:
		var who1: Dictionary = _pick_sender_for_role(sim, "orderly")
		candidates.append({
			"header": "Задача от сотрудника: " + str(who1.sender),
			"title": "Уют и чистота в холле",
			"role": str(who1.role), "sender": str(who1.sender), "rank": str(who1.rank),
			"quote": "Это место можно полностью преобразить! Купить парочку растений, удобные скамейки, урны у дверей. А в идеале ещё и мусор в коридоре убрать!",
			"task": "Требуемая привлекательность больницы: 75%",
			"metric": "attractiveness", "base_val": 0, "target": 75, "unit": "%",
			"days": 120, "cash": 3000, "rep": 12, "morale": true, "rp": 0,
		})
	if unowned_lots_count(sim) > 0 and not existing_metrics.has("expand_wing") and (sim.S.rooms.size() >= 4 or day >= 12):
		var who2: Dictionary = _pick_sender_for_role(sim, "receptionist")
		candidates.append({
			"header": "Предложение расширения: " + str(who2.sender),
			"title": "Докупка нового крыла корпуса",
			"role": str(who2.role), "sender": str(who2.sender), "rank": str(who2.rank),
			"quote": "Очереди уже упираются фикусам в листья, а новые отделения ставить тесно! Докупите соседнее крыло здания — мэрия выделит субсидию на обустройство.",
			"task": "Докупить крыло здания (новое место в корпусе)",
			"metric": "expand_wing", "base_val": owned_lots_count(sim), "target": 1, "unit": "",
			"days": 150, "cash": 3500, "rep": 16, "morale": true, "rp": 0,
		})
	var has_mach: bool = sim.S.rooms.any(func(r): return not r.get("par") and sim.drm(r.type).get("machine"))
	if has_mach and not existing_metrics.has("machine_care") and avg_machine_cond(sim) < 88:
		var who3: Dictionary = _pick_sender_for_role(sim, "handyman")
		candidates.append({
			"header": "Рапорт мастерской: " + str(who3.sender),
			"title": "Профилактика медтехники",
			"role": str(who3.role), "sender": str(who3.sender), "rank": str(who3.rank),
			"quote": "Аппараты гудят так, словно собираются улететь без пациентов! Поднимем среднюю исправность приборов хотя бы до 88%, пока не пришлось вызывать пожарных.",
			"task": "Средняя исправность всех аппаратов: 88%",
			"metric": "machine_care", "base_val": 0, "target": 88, "unit": "%",
			"days": 90, "cash": 2800, "rep": 10, "morale": true, "rp": 45,
		})
	if sim.S.staff.size() >= 3 and not existing_metrics.has("staff_skill"):
		var who4: Dictionary = _pick_sender_for_role(sim, "nurse")
		var need_n: int = maxi(2, skilled_staff_count(sim, 65) + 1)
		candidates.append({
			"header": "Инициатива отделения: " + str(who4.sender),
			"title": "Повышение квалификации штата",
			"role": str(who4.role), "sender": str(who4.sender), "rank": str(who4.rank),
			"quote": "Хватит лечить сложные диагнозы добрым словом и зелёнкой! Отправим коллег на курсы или в учебный класс — пациенты сразу почувствуют разницу.",
			"task": "Сотрудников с навыком ≥65: %d чел." % need_n,
			"metric": "staff_skill", "base_val": 0, "target": need_n, "unit": "",
			"days": 120, "cash": 3400, "rep": 14, "morale": true, "rp": 0,
		})
	if not existing_metrics.has("cure_delta"):
		var who5: Dictionary = _pick_sender_for_role(sim, "doctor")
		var add_c: int = 5 + mini(5, int(sim.S.lv))
		candidates.append({
			"header": "Вызов от коллеги: " + str(who5.sender),
			"title": "Ударная смена без очередей",
			"role": str(who5.role), "sender": str(who5.sender), "rank": str(who5.rank),
			"quote": "В районной поликлинике прорвало трубу с валерьянкой — все больные идут к нам! Примем и вылечим дополнительную волну пациентов в срок.",
			"task": "Вылечить дополнительно %d пациентов" % add_c,
			"metric": "cure_delta", "base_val": int(sim.S.get("cured", 0)), "target": add_c, "unit": "",
			"days": 90, "cash": 3600, "rep": 15, "morale": true, "rp": 0,
		})
	if candidates.is_empty(): return
	var pick_i: int = absi(hash("prob_pick:%d:%d:%d" % [int(sim.S.lv), day, inbox.size()])) % candidates.size()
	var chosen: Dictionary = candidates[pick_i]
	var lid: int = int(st.get("seq", 1))
	st.seq = lid + 1
	var letter := {
		"id": lid,
		"kind": "problem",
		"stage_idx": -1,
		"header": str(chosen.header),
		"title": str(chosen.title),
		"role": str(chosen.role),
		"sender": str(chosen.sender),
		"rank": str(chosen.rank),
		"quote": str(chosen.quote),
		"task": str(chosen.task),
		"metric": str(chosen.metric),
		"base_val": int(chosen.base_val),
		"progress": 0,
		"target": int(chosen.target),
		"unit": str(chosen.unit),
		"days": int(chosen.days),
		"due_day": day + int(chosen.days),
		"status": "pending_accept",
		"seen": false,
		"cash": int(chosen.cash),
		"rep": int(chosen.rep),
		"morale": bool(chosen.morale),
		"rp": int(chosen.rp),
		"unlock_rooms": [],
	}
	_refresh_letter_progress(sim, letter)
	inbox.append(letter)
	st.inbox = inbox
	sim.msg("✉ Новое письмо во «Входящих» от %s (%s)!" % [str(chosen.sender), str(chosen.rank)], true, "inbox")
	sim.snd("pa_chime")

static func accept_letter(sim, letter_id: int) -> bool:
	if not is_enabled(sim): return false
	var st: Dictionary = state(sim)
	for item in st.get("inbox", []):
		if int(item.get("id", -1)) == letter_id:
			item.seen = true
			if str(item.get("status", "")) == "pending_accept":
				item.status = "active"
				var d_span: int = int(item.get("days", 100))
				item.due_day = int(sim.S.get("day", 0)) + d_span
				if str(item.get("metric", "")) == "cure_delta":
					item.base_val = int(sim.S.get("cured", 0))
				elif str(item.get("metric", "")) == "expand_wing":
					item.base_val = owned_lots_count(sim)
				_refresh_letter_progress(sim, item)
				sim.msg("📋 Задача принята: «%s»!" % str(item.get("title", "")))
				sim.snd("click")
				tick(sim)
				return true
	return false

static func decline_letter(sim, letter_id: int) -> bool:
	if not is_enabled(sim): return false
	var st: Dictionary = state(sim)
	var inbox: Array = st.get("inbox", [])
	for i in inbox.size():
		var item: Dictionary = inbox[i]
		if int(item.get("id", -1)) == letter_id and str(item.get("kind", "")) == "problem":
			item.status = "declined"
			item.seen = true
			inbox.remove_at(i)
			var arch: Array = st.get("archive", [])
			arch.push_front(item)
			if arch.size() > 24: arch.resize(24)
			st.archive = arch
			st.inbox = inbox
			sim.msg("✉ Запрос «%s» отклонён и перемещён в архив." % str(item.get("title", "")))
			sim.snd("click")
			return true
	return false

static func _refresh_letter_progress(sim, item: Dictionary) -> bool:
	var metric: String = str(item.get("metric", "cured"))
	var target: int = maxi(1, int(item.get("target", 1)))
	var prog: int = 0
	var met: bool = false
	match metric:
		"starter_and_cured":
			var has_core: bool = sim.first_room("reception") != null and sim.first_room("gp") != null and sim.first_room("pharmacy") != null
			prog = int(sim.S.get("cured", 0))
			met = has_core and prog >= target
		"ward_and_cured":
			var has_ward: bool = sim.first_room("ward") != null
			prog = int(sim.S.get("cured", 0))
			met = has_ward and prog >= target
		"cured":
			prog = int(sim.S.get("cured", 0))
			met = prog >= target
		"cure_delta":
			prog = maxi(0, int(sim.S.get("cured", 0)) - int(item.get("base_val", 0)))
			met = prog >= target
		"attractiveness":
			prog = attractiveness_pct(sim)
			met = prog >= target
		"expand_wing":
			prog = maxi(0, owned_lots_count(sim) - int(item.get("base_val", 0)))
			met = prog >= target or unowned_lots_count(sim) == 0
		"machine_care":
			var has_any_m: bool = sim.S.rooms.any(func(r): return not r.get("par") and sim.drm(r.type).get("machine"))
			prog = avg_machine_cond(sim) if has_any_m else 0
			met = has_any_m and prog >= target
		"staff_skill":
			prog = skilled_staff_count(sim, 65)
			met = prog >= target
		_:
			prog = int(sim.S.get("cured", 0))
			met = prog >= target
	item.progress = prog
	return met

static func _grant_rewards_and_archive(sim, item: Dictionary, inbox_idx: int) -> void:
	var st: Dictionary = state(sim)
	var inbox: Array = st.get("inbox", [])
	item.status = "done"
	item.seen = true
	inbox.remove_at(inbox_idx)
	var arch: Array = st.get("archive", [])
	arch.push_front(item)
	if arch.size() > 24: arch.resize(24)
	st.archive = arch
	st.inbox = inbox

	var cash_rw: int = int(item.get("cash", 0))
	var rep_rw: int = int(item.get("rep", 0))
	var rp_rw: int = int(item.get("rp", 0))
	if cash_rw > 0:
		sim.cash("grants", float(cash_rw))
		sim.S.earn = sim.gnum(sim.S, "earn", 0) + float(cash_rw)
	if rep_rw > 0:
		sim.change_reputation(rep_rw, "missions")
	if rp_rw > 0:
		sim.S.rp = float(sim.S.get("rp", 0.0)) + float(rp_rw)
	if bool(item.get("morale", false)):
		var boost_until: float = float(sim.S.get("t", 0.0)) + sim.DAY * 5.0
		for s in sim.S.staff:
			s.inspired_until = maxf(float(s.get("inspired_until", 0.0)), boost_until)
			s.fat = maxf(0.0, float(s.get("fat", 0.0)) - 22.0)

	var story := str(item.get("kind", "")) == "story"
	var next_stage := int(item.get("stage_idx", 0)) + 1
	var unlock_keys: Array = item.get("unlock_rooms", []).duplicate()
	if story and next_stage >= 3:
		unlock_keys.append_array(sim.L().rooms)
	var guides: Array = st.get_or_add("room_guides", [])
	var unl_names := PackedStringArray()
	for rk in unlock_keys:
		var rks: String = str(rk)
		if not sim.D.rooms.has(rks) or rks not in sim.L().rooms: continue
		if is_room_locked(sim, rks):
			unl_names.append(str(sim.drm(rks).name))
			if not guides.has(rks): guides.append(rks)
		st.unl_rooms[rks] = 1

	sim.snd("win")
	if story:
		st.stage = next_stage
		var unl_txt: String = (" · Открыто: " + ", ".join(unl_names)) if not unl_names.is_empty() else ""
		sim.msg("🏅 Этап выполнен: «%s»! +$%d%s" % [str(item.get("title", "")), cash_rw, unl_txt], true, "rooms" if not unl_names.is_empty() else "")
		if next_stage < 3:
			_deliver_story_stage(sim, next_stage, true)
	else:
		sim.msg("✅ Задача выполнена: «%s»! Награда +$%d и подъём настроения персонала!" % [str(item.get("title", "")), cash_rw], true)

static func tick(sim) -> void:
	if not is_enabled(sim): return
	var st: Dictionary = state(sim)
	var inbox: Array = st.get("inbox", [])
	var day: int = int(sim.S.get("day", 0))
	for i in range(inbox.size() - 1, -1, -1):
		var item: Dictionary = inbox[i]
		var done_now: bool = _refresh_letter_progress(sim, item)
		var st_code: String = str(item.get("status", "active"))
		var due: int = int(item.get("due_day", -1))
		if st_code == "active" and done_now:
			_grant_rewards_and_archive(sim, item, i)
			# Story stage completion mutates inbox; break and re-evaluate next tick cleanly.
			return
		if due > 0 and day > due and st_code in ["active", "pending_accept"] and str(item.get("kind", "")) == "problem":
			item.status = "expired"
			item.seen = true
			inbox.remove_at(i)
			var arch: Array = st.get("archive", [])
			arch.push_front(item)
			if arch.size() > 24: arch.resize(24)
			st.archive = arch
			st.inbox = inbox
			if st_code == "active":
				sim.change_reputation(-6.0, "missions")
				sim.msg("⌛ Истёк срок задачи «%s» (−6 репутации)." % str(item.get("title", "")))

static func on_day(sim) -> void:
	if not is_enabled(sim): return
	tick(sim)
	maybe_spawn_problem(sim)

static func reward_summary(sim, item: Dictionary) -> String:
	var parts := PackedStringArray()
	if bool(item.get("morale", false)):
		parts.append("+25% Настроение")
	var cash_v: int = int(item.get("cash", 0))
	if cash_v > 0:
		parts.append("+$%d" % cash_v)
	var rep_v: int = int(item.get("rep", 0))
	if rep_v > 0:
		parts.append("+%d Реп." % rep_v)
	var rp_v: int = int(item.get("rp", 0))
	if rp_v > 0:
		parts.append("+%d 🔬" % rp_v)
	var unl: Array = item.get("unlock_rooms", [])
	if not unl.is_empty():
		var rnames := PackedStringArray()
		for rk in unl:
			if sim.D.rooms.has(str(rk)):
				rnames.append("«" + str(sim.drm(str(rk)).name) + "»")
		if not rnames.is_empty():
			parts.append("Откроет: " + ", ".join(rnames))
	return ", ".join(parts)

static func valid_state(s: Dictionary) -> bool:
	var mv = s.get("missions_v1")
	if mv == null:
		return true
	if not (mv is Dictionary):
		return false
	if not (mv.get("on") is bool):
		return false
	if not (mv.get("stage") is int or mv.get("stage") is float):
		return false
	if not (mv.get("unl_rooms") is Dictionary):
		return false
	var guides = mv.get("room_guides", [])
	if not guides is Array or guides.size() > 80: return false
	for key in guides:
		if not key is String: return false
	for key in ["inbox", "archive"]:
		var arr = mv.get(key)
		if not (arr is Array):
			return false
		for entry in arr:
			if not (entry is Dictionary) or not (entry.get("title") is String):
				return false
	return true
