# SimplPOS Kassa для Windows x64

Этот установщик подключает кассу к `https://pos-api.simpl.uz/api/v1/`. Для входа нужна учётная запись на продовом сервере.

## Сборка

На сборочной Windows нужны Flutter 3.44.1 x64, Visual Studio с компонентом Desktop development with C++, Inno Setup 6 и подписанный Microsoft `vc_redist.x64.exe`. Из корня репозитория выполните:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\deploy\windows\api\build.ps1 -VcRedist C:\payload\vc_redist.x64.exe
```

Для пользовательской установки Inno Setup передайте полный путь к `ISCC.exe` через `-InnoCompiler`. Готовый EXE появится в `deploy\windows\out`.

## Установка

Запустите EXE, подтвердите запрос Windows на установку и откройте **SimplPOS Kassa** из меню «Пуск». При переносе старого профиля кассы задайте продовый URL в **Server sozlamalari**, если там сохранён другой адрес.

## Автообновление

Первую сборку с автообновлением установите вручную. Для каждого выпуска увеличивайте
трёхкомпонентную версию в `desktop_pos/pubspec.yaml`. Используйте сертификат подписи кода
в `Cert:\CurrentUser\My` и SignTool из Windows SDK.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\deploy\windows\api\build.ps1 `
  -VcRedist C:\payload\vc_redist.x64.exe `
  -UpdateFeed https://pos-api.simpl.uz/api/v1/updates/windows-x64.json `
  -SigningThumbprint YOUR_CERTIFICATE_THUMBPRINT `
  -SignTool C:\tools\signtool.exe
```

На сервере задайте `SIMPLPOS_WINDOWS_UPDATE_DIR=/srv/simplpos/windows-updates`
и предоставьте процессу Django права чтения каталога. В контейнерном развёртывании
подключите каталог как постоянный том. После применения настройки манифест будет
доступен по `/api/v1/updates/windows-x64.json`, а EXE по соседнему адресу с его именем.

Скопируйте в каталог подписанный EXE под его версионным именем. Затем поместите
новый манифест в тот же каталог под временным именем и переименуйте его в
`windows-x64.json`, чтобы сервер не увидел частично записанный файл.
При повторной сборке увеличьте версию. Старые EXE оставьте доступными для касс,
которые уже прочитали предыдущий манифест.

Касса проверяет манифест при запуске и предлагает установку на экране входа
и на экране закрытой смены. Загрузка начинается после подтверждения кассиром.
Перед запуском EXE проверяются SHA-256, доверенная подпись, сертификат издателя
и версия, записанная в подписанном файле. При смене сертификата или URL
манифеста установите сборку с новыми настройками вручную.
