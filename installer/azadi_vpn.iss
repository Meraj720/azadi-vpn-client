; Azadi VPN — Windows Bilingual (EN + FA) Inno Setup 7 Installer Script
; Compiles against Release output of `flutter build windows --release`.

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

#define MyAppName "Azadi VPN"
#define MyAppPublisher "Azadi VPN (azadivpn.me)"
#define MyAppURL "https://azadivpn.me"
#define MyAppExeName "azadi_vpn.exe"
#define MyServiceExeName "AzadiVpnService.exe"
#define MyServiceName "AzadiVpnService"
#define MyReleaseDir "..\app\build\windows\x64\runner\Release"

[Setup]
AppId={{7E4B6C9A-2F58-4D9C-A4E1-9D38B7F4E201}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
PrivilegesRequired=admin
DefaultDirName={autopf}\Azadi VPN
DefaultGroupName=Azadi VPN
DisableProgramGroupPage=yes
DisableWelcomePage=no
AllowNoIcons=yes
LicenseFile=..\LICENSE
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
WizardImageFile=assets\wizard_sidebar.png
WizardSmallImageFile=assets\wizard_header.png
WizardStyle=modern dark includetitlebar hidebevels
WizardBackColor=#0B1020
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
OutputDir=..\app\build\windows\installer
OutputBaseFilename=AzadiVPN-Setup-{#MyAppVersion}-x64
Compression=lzma2/ultra64
SolidCompression=yes
ShowLanguageDialog=yes
AppMutex=Local\AzadiVPN_SingleInstance_Mutex
CloseApplications=yes
CloseApplicationsFilter=*.exe
RestartApplications=no
VersionInfoVersion={#MyAppVersion}.0
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Installer
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "persian"; MessagesFile: "compiler:Default.isl,Languages\Farsi.isl"

[CustomMessages]
english.InstallingService=Installing and starting Azadi VPN Tunnel Service...
persian.InstallingService=در حال نصب و راه‌اندازی سرویس تونل Azadi VPN...
english.CreateDesktopIcon=Create a &desktop shortcut
persian.CreateDesktopIcon=ایجاد میانبر روی &دسکتاپ
english.AdditionalIcons=Additional shortcuts:
persian.AdditionalIcons=میانبرهای اضافی:
english.LaunchProgram=Launch %1
persian.LaunchProgram=اجرای %1
english.UninstallProgram=Uninstall %1
persian.UninstallProgram=حذف %1

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#MyReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyServiceExeName}"; Parameters: "--install"; Flags: runhidden waituntilterminated; StatusMsg: "{cm:InstallingService}"
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\{#MyServiceExeName}"; Parameters: "--uninstall"; Flags: runhidden waituntilterminated; RunOnceId: "UninstallAzadiVpnService"

[UninstallDelete]
Type: files; Name: "{app}\default_locale.txt"

[Code]
procedure StopExistingAzadiProcesses();
var
  ResultCode: Integer;
begin
  // Gracefully stop an earlier AzadiVpnService instance so AzadiVpnService.exe
  // and core binaries can be cleanly overwritten during upgrades.
  Exec(ExpandConstant('{sys}\sc.exe'), 'stop {#MyServiceName}', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(600);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM {#MyAppExeName}', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM sing-box.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM aether.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(300);
end;

procedure WriteInstallerDefaultLocale();
var
  LocaleValue: AnsiString;
begin
  if ActiveLanguage = 'persian' then
    LocaleValue := 'fa'
  else
    LocaleValue := 'en';
  SaveStringToFile(ExpandConstant('{app}\default_locale.txt'), LocaleValue, False);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
  begin
    StopExistingAzadiProcesses();
  end
  else if CurStep = ssPostInstall then
  begin
    WriteInstallerDefaultLocale();
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  ResultCode: Integer;
begin
  if CurUninstallStep = usUninstall then
  begin
    Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM {#MyAppExeName}', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    Sleep(300);
  end;
end;
