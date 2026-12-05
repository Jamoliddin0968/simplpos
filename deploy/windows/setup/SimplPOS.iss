#ifndef Payload
  #error Pass the absolute payload directory with /DPayload
#endif

[Setup]
AppId=SimplPOS.Local
AppName=SimplPOS Local
AppVersion=1.0.0
DefaultDirName={autopf}\SimplPOS
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=SimplPOS-Setup-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
UninstallDisplayIcon={app}\cashier\simplpos_cashier.exe
SetupLogging=yes

[Files]
Source: "{#Payload}\*"; DestDir: "{app}"; Excludes: "vc_redist.x64.exe"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#Payload}\vc_redist.x64.exe"; Flags: dontcopy

[Icons]
Name: "{commondesktop}\SimplPOS Kassa"; Filename: "{app}\cashier\simplpos_cashier.exe"
Name: "{commonprograms}\SimplPOS Kassa"; Filename: "{app}\cashier\simplpos_cashier.exe"

[Run]
Filename: "{app}\cashier\simplpos_cashier.exe"; Description: "Open SimplPOS Kassa"; Flags: postinstall nowait skipifsilent runasoriginaluser

[Code]
var
  AdminPage: TInputQueryWizardPage;

procedure InitializeWizard;
begin
  AdminPage := CreateInputQueryPage(wpWelcome, 'SimplPOS administrator',
    'Create a password for the admin account.', 'Enter the same password twice.');
  AdminPage.Add('Password (10 characters or more):', True);
  AdminPage.Add('Confirm password:', True);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if CurPageID = AdminPage.ID then begin
    Result := (Length(Trim(AdminPage.Values[0])) >= 10) and
      (AdminPage.Values[0] = AdminPage.Values[1]);
    if not Result then
      MsgBox('Use at least 10 characters and enter the same password twice.', mbError, MB_OK);
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Code: Integer;
begin
  Result := '';
  if DirExists(ExpandConstant('{commonappdata}\SimplPOS')) then begin
    Result := 'SimplPOS data already exists. This installer supports a new installation only.';
    Exit;
  end;
  ExtractTemporaryFile('vc_redist.x64.exe');
  if not Exec(ExpandConstant('{tmp}\vc_redist.x64.exe'), '/install /quiet /norestart',
    '', SW_HIDE, ewWaitUntilTerminated, Code) then begin
    Result := 'Could not launch Microsoft Visual C++ Redistributable.';
    Exit;
  end;
  if (Code = 3010) or (Code = 1641) then begin
    NeedsRestart := True;
    Result := 'Restart Windows and run SimplPOS Setup again.';
  end else if (Code <> 0) and (Code <> 1638) then
    Result := 'Microsoft Visual C++ Redistributable failed. Code: ' + IntToStr(Code);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Code: Integer;
  PasswordFile: String;
  PasswordLines: TArrayOfString;
begin
  if CurStep = ssPostInstall then begin
    PasswordFile := ExpandConstant('{tmp}\simplpos-admin-password');
    SetArrayLength(PasswordLines, 1);
    PasswordLines[0] := AdminPage.Values[0];
    if not SaveStringsToUTF8File(PasswordFile, PasswordLines, False) then
      RaiseException('Could not prepare the administrator account.');
    try
      if not Exec(ExpandConstant('{app}\python\python.exe'),
        '"' + ExpandConstant('{app}\provision.py') + '" install "' + PasswordFile + '"',
        ExpandConstant('{app}'), SW_SHOW, ewWaitUntilTerminated, Code) or (Code <> 0) then
        RaiseException('SimplPOS setup failed. Check the service output and ProgramData\SimplPOS\logs.');
    finally
      DeleteFile(PasswordFile);
    end;
  end;
end;

function InitializeUninstall(): Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{app}\python\python.exe'),
    '"' + ExpandConstant('{app}\provision.py') + '" uninstall',
    ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
  if not Result then
    MsgBox('Could not stop SimplPOS services. Close the cashier and try again.', mbError, MB_OK);
end;
