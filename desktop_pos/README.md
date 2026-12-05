# SimplPOS Kassa

Flutter-касса для Windows и macOS и приложение управления магазином и кассой для Android. В приложении доступны кассовые операции через тот же API, что и в веб-версии SimplPOS. Для работы нужны учётная запись, доступная касса и подключение к серверу.

## Подключение

На экране входа откройте **Server sozlamalari** и укажите адрес API, например `https://pos.example.com/api/v1/`. HTTP доступен для локального сервера. Адрес по умолчанию — `http://127.0.0.1:8000/api/v1/`. Для сборки с предустановленным адресом передайте `--dart-define=SIMPLPOS_API_URL=https://pos.example.com/api/v1/`.

Сканер должен работать как клавиатура и добавлять Enter после штрихкода. Для печати выберите установленный в операционной системе принтер. Для чеков и отчётов приложение формирует PDF шириной 80 мм.

## Сборка

Команды выполняются из `desktop_pos/`. Используется Flutter 3.44.1 или совместимая версия с Dart 3.12.1.

```sh
flutter pub get
flutter analyze
flutter test
```

На macOS с Xcode и CocoaPods:

```sh
flutter build macos --release
```

Приложение появится в `build/macos/Build/Products/Release/simplpos_cashier.app`.

На Windows с Visual Studio и компонентом **Desktop development with C++**:

```powershell
flutter build windows --release
```

На Windows x64 приложение и его зависимости появятся в `build/windows/x64/runner/Release/`. Для запуска на другом компьютере переносите папку целиком.

## Архитектура Flutter

| Папка | Ответственность |
| --- | --- |
| `lib/presentation/` | Экраны, диалоги, общие виджеты и локальное состояние форм |
| `lib/application/` | Провайдеры Riverpod, сессия кассира, корзина и жизненный цикл оформления продажи |
| `lib/domain/` | Позиция корзины и данные печатных чеков и отчётов |
| `lib/data/` | Django API и системная печать PDF |
| `lib/core/` | Общие преобразования JSON, сумм и дат |

`main.dart` загружает настройки и создаёт `ProviderScope`. Новые маршруты HTTP добавляются в `data/pos_api.dart`. Экраны вызывают именованные операции, а провайдер корзины привязан к подключению, кассиру и смене. Модели в `domain/` используют только Dart и общие функции из `core/`.

Тесты подменяют фабрику API через Riverpod и проверяют основной кассовый сценарий при ширине окна 1024 и 1440 px.

## Android · SimplPOS на телефоне

Android использует тот же Flutter-проект и Django API, что и настольная касса. После входа владелец с правами управления увидит раздел **Boshqaruv**. Кассир с правами на продажи и смены увидит кассу. Для внешнего сервера укажите HTTPS в **Server sozlamalari**.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm64
```

Тестовый APK появится в `build/app/outputs/flutter-apk/app-debug.apk`. Он подходит для установки на Galaxy A17 во время пилота. Публикация требует отдельного ключа подписи.

Для оплаты картой примите сумму на банковском терминале, затем отметьте подтверждение в окне оплаты SimplPOS. После ошибки связи повторите отправку чека из SimplPOS с той же оплатой. Платёж на терминале выполняется один раз. Фискализация ведётся действующим способом магазина.

## API-клиент Flutter

Dio выполняет запросы, Retrofit генерирует клиент из `lib/data/api/pos_rest_client.dart`, а `json_serializable` генерирует преобразования моделей из `lib/data/api/payloads.dart`. После изменения объявлений клиента или моделей обновите файлы `.g.dart` и сохраните их вместе с исходниками.

```sh
flutter pub get
dart run build_runner build
flutter analyze
flutter test
```
