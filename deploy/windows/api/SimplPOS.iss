#ifndef Payload
  #error Pass the Flutter Windows release directory with /DPayload
#endif
#ifndef AppVersion
  #error Pass the application version with /DAppVersion
#endif
#ifndef VcRedist
  #error Pass the x64 Microsoft Visual C++ Redistributable with /DVcRedist
#endif

[Setup]
AppId=SimplPOS.Kassa.Api
AppName=SimplPOS Kassa
AppVersion={#AppVersion}
VersionInfoVersion={#AppVersion}
CloseApplications=yes
DefaultDirName={autopf}\SimplPOS Kassa
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=SimplPOS-Kassa-API-{#AppVersion}-Setup-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayIcon={app}\simplpos_cashier.exe

[Files]
Source: "{#Payload}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#VcRedist}"; DestName: "vc_redist.x64.exe"; Flags: dontcopy

[Icons]
Name: "{commonprograms}\SimplPOS Kassa"; Filename: "{app}\simplpos_cashier.exe"

[Run]
Filename: "{app}\simplpos_cashier.exe"; Description: "Open SimplPOS Kassa"; Flags: postinstall nowait skipifsilent runasoriginaluser; Check: CanRunCashier


[Code]
var
  RuntimeNeedsRestart: Boolean;

function NeedRestart(): Boolean;
begin
  Result := RuntimeNeedsRestart;
end;

function CanRunCashier(): Boolean;
begin
  Result := not RuntimeNeedsRestart;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ExitCode: Integer;
begin
  ExtractTemporaryFile('vc_redist.x64.exe');
  if not Exec(ExpandConstant('{tmp}\vc_redist.x64.exe'), '/install /quiet /norestart',
    '', SW_HIDE, ewWaitUntilTerminated, ExitCode) then
    Result := 'Could not start the Microsoft Visual C++ Redistributable.'
  else if (ExitCode = 3010) or (ExitCode = 1641) then begin
    RuntimeNeedsRestart := True;
    Result := '';
  end
  else if (ExitCode <> 0) and (ExitCode <> 1638) then
    Result := 'Microsoft Visual C++ Redistributable failed. Code: ' + IntToStr(ExitCode)
  else
    Result := '';
end;
