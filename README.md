# KazakhTelecom — жергілікті толық проект

## 1. Сайт пен сервер

Node.js 22.13+ керек. Қосымша npm пакеттері қажет емес.
Проект папкасындағы терминалда:

```powershell
node server/server.mjs
```

Немесе `start-local.cmd` файлын ашыңыз. Терминалды ашық қалдырыңыз.
Сайт: **http://localhost:8080**. Сервер сайтты өзі береді; Live Server міндетті емес.
API күйі: http://localhost:8080/api/health.
HTML файлын file:// арқылы тікелей ашпаңыз.

## 2. Flutter қосымшасы

VS Code-та `mobile` папкасын ашыңыз. Android эмуляторын қосыңыз.

```powershell
cd mobile
flutter pub get
flutter run
```

Эмулятор серверге **http://10.0.2.2:8080** арқылы қосылады — бұл адрес кодта әдепкі қойылған.
Кіру экранының төменгі жағындағы сервер адресін басып, өзгертуге болады.
Windows-та іске қоссаңыз, әдепкі адрес **http://127.0.0.1:8080**.
Windows плагиндеріне symlink қажет болғандықтан `flutter pub get` Developer Mode сұрауы мүмкін: Windows Settings → System → Advanced → Developer Mode параметрін қосыңыз.

Қосымшада жаңа аккаунт ашыңыз. Ескі офлайн аккаунттар серверге автоматты көшірілмейді.

## 3. Бірге тексеру

1. Серверді іске қосыңыз.
2. Браузерде http://localhost:8080 ашып, сауалнама толтырып жіберіңіз.
3. Эмулятордағы қосымшаға кіріңіз. Жаңа өтінім 5 секунд ішінде көрінеді; «Жаңарту» да бар.
4. «Өзіме алу» басыңыз — клиент ортақ тізімнен «Менің» бөліміне өтеді.
5. Жұмысты аяқтасаңыз, клиент «Аяқталған» бөліміне өтеді.
6. Басқа аккаунт сол клиентті өз тізімінде көрмейді. Өтінімді бір мезетте екі адам ала алмайды.

Сайт пен қосымша **бір серверге** бағытталуы керек. Деплой және Netlify қажет емес.
Сервер қайта іске қосылғанда деректер сақталады: `server/data/telecom.sqlite`.
Қосымшадағы SQLite — серверден келген тізімнің кэші; байланыс жоқта тек бұрын оқылған тізім көрінеді.
Өзгерту, алу, аяқтау және жою үшін сервермен байланыс керек.

## Нақты телефон (қажет болса)

Телефон мен компьютер бір Wi-Fi желісінде болуы керек.
Серверді LAN-ға ашып іске қосыңыз:

```powershell
$env:HOST = '0.0.0.0'
node server/server.mjs
```

`ipconfig` арқылы компьютердің IPv4 адресін біліңіз.
Қосымшадағы сервер адресін `http://КОМПЬЮТЕР_IP:8080` етіп қойыңыз.
Windows Firewall сұраса, өзіңіздің Private желіңізге рұқсат беріңіз.
Телефон браузерінен сайтты да ашу үшін серверге сол origin-ді беріңіз:

```powershell
$env:ALLOWED_ORIGINS = 'http://192.168.1.10:8080'
```

Мұндағы IP-ді өз компьютеріңіздің IP-іне ауыстырып, серверді қайта іске қосыңыз.
Әдепкі сервер тек компьютерде/эмуляторда қолжетімді; интернетке жарияланбайды.

## Құрылым

- `index.html` — клиент сауалнамасы, fetch арқылы өтінім жібереді.
- `server/server.mjs` — Node HTTP API, SQLite, авторизация, клиентті бекіту.
- `mobile/lib/remote_store.dart` — Dart API клиенті және SQLite кэші.
- `mobile/lib/data.dart` — модельдер мен SQLite CRUD.
- `mobile/lib/main.dart` — Flutter экрандары.

API: `POST /api/auth/register`, `POST /api/auth/login`, `POST /api/auth/logout`,
`GET /api/auth/me`, `POST /api/leads` (сауалнама),
`GET /api/leads?scope=new|active|done&service=home&search=...`,
`POST /api/leads/:id/claim`, `PATCH /api/leads/:id`,
`POST /api/leads/:id/transition`, `DELETE /api/leads/:id`,
`POST /api/leads/import`.

Хантер API-ы Bearer токенін талап етеді; иесі серверде анықталады.
Өзіндік тіркелу — жергілікті прототипке арналған; қызметкер мәртебесін ресми тексеру жоқ.
HTTP тек жергілікті debug режиміне арналған. Нақты жариялауда HTTPS және қызметкерлерге басқарылатын қолжетімділік қажет.

## Тесттер

```powershell
cd server
node --test
cd ../mobile
flutter analyze
flutter test
```

RemoteStore тесті Node.js орнатылғанын талап етеді: ол уақытша жадтағы SQLite серверін көтеріп, нақты Dart → HTTP → Node байланысын тексереді.
Server тесттері тұрақты деректі, екі хантердің қатар алуын, иелік шектеулерін және сайттағы нақты JavaScript жіберу логикасын тексереді.

Node-тың [SQLite API](https://nodejs.org/api/sqlite.html) және [crypto API](https://nodejs.org/api/crypto.html) қолданылады. Орнатылған Node 22 нұсқасында SQLite experimental warning көрсетуі мүмкін.

1. Сервер мен сайтты ашу 
node server/server.mjs
2. Мобильді қосымшаны ашу
cd mobile
flutter pub get
flutter run