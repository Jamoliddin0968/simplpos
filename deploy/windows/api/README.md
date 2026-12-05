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
  -UpdateFeed https://updates.example.com/simplpos/windows-x64.json `
  -SigningThumbprint YOUR_CERTIFICATE_THUMBPRINT `
  -SignTool C:\tools\signtool.exe
```

Сначала загрузите подписанный EXE на HTTPS-хостинг, затем опубликуйте рядом
`windows-x64.json` как указатель на новый выпуск. Оба URL должны отдавать файлы
напрямую, без перенаправлений. Сохраняйте прежние версионные EXE доступными для
касс, успевших прочитать предыдущий манифест.

Касса проверяет манифест при запуске и предлагает установку на экране входа
и на экране закрытой смены. Загрузка начинается после подтверждения кассиром.
Перед запуском EXE проверяются SHA-256, доверенная подпись, сертификат издателя
и версия, записанная в подписанном файле. При смене сертификата или URL
манифеста установите сборку с новыми настройками вручную.
