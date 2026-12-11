# Analyse de l'espace disque par categorie (lancee par infos-systeme.ahk en arriere-plan)
$ErrorActionPreference = 'SilentlyContinue'
$opt = [System.IO.EnumerationOptions]::new()
$opt.RecurseSubdirectories = $true
$opt.IgnoreInaccessible = $true
$opt.AttributesToSkip = [IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Offline -bor [IO.FileAttributes]0x40000 -bor [IO.FileAttributes]0x400000
function Size([string[]]$paths) {
  $t = [long]0
  foreach ($p in $paths) {
    if (Test-Path -LiteralPath $p) {
      foreach ($f in [IO.DirectoryInfo]::new($p).EnumerateFiles('*', $opt)) { $t += $f.Length }
    }
  }
  return $t
}
$u = $env:USERPROFILE; $pf = $env:ProgramFiles; $pf86 = ${env:ProgramFiles(x86)}
$gPF = Size @("$pf86\Steam\steamapps", "$pf\Steam\steamapps", "$pf\Epic Games")
$gOut = Size @('C:\Riot Games', 'C:\XboxGames', "$u\AppData\Roaming\.minecraft")
$res = [ordered]@{
  apps  = (Size @($pf, $pf86, "$u\AppData\Local\Programs")) - $gPF
  games = $gPF + $gOut
  img   = Size @("$u\Pictures")
  vid   = Size @("$u\Videos")
  mus   = Size @("$u\Music")
  docs  = Size @("$u\Documents", "$u\Desktop")
  dl    = Size @("$u\Downloads")
}
# autres disques internes (2e SSD) : dossiers de jeux, Program Files, Downloads, sinon type de fichier
$opt2 = [System.IO.EnumerationOptions]::new()
$opt2.RecurseSubdirectories = $true
$opt2.IgnoreInaccessible = $true
$opt2.AttributesToSkip = $opt.AttributesToSkip -bor [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System
$ext = @{}
foreach ($e in 'jpg jpeg png gif bmp webp heic heif tif tiff raw cr2 cr3 nef arw dng psd svg'.Split(' ')) { $ext[".$e"] = 'img' }
foreach ($e in 'mp4 mkv mov avi wmv webm m4v mts m2ts flv 3gp'.Split(' ')) { $ext[".$e"] = 'vid' }
foreach ($e in 'mp3 flac wav m4a aac ogg opus wma aiff'.Split(' ')) { $ext[".$e"] = 'mus' }
foreach ($e in 'pdf doc docx xls xlsx ppt pptx odt ods odp txt md rtf csv epub'.Split(' ')) { $ext[".$e"] = 'docs' }
$games = '\\(steamapps|SteamLibrary|XboxGames|Epic Games|Riot Games|GOG Games|EA Games|Ubisoft Game Launcher|Battle\.net)\\'
$more = ''
foreach ($d in [IO.DriveInfo]::GetDrives()) {
  if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady -or $d.Name -eq 'C:\') { continue }
  $r = [ordered]@{ apps = [long]0; games = [long]0; img = [long]0; vid = [long]0; mus = [long]0; docs = [long]0; dl = [long]0 }
  foreach ($f in $d.RootDirectory.EnumerateFiles('*', $opt2)) {
    $p = $f.FullName
    if ($p -match $games) { $k = 'games' }
    elseif ($p -match '^.:\\Program Files') { $k = 'apps' }
    elseif ($p -match '\\Downloads\\') { $k = 'dl' }
    else { $k = $ext[$f.Extension] }
    if ($k) { $r[$k] += $f.Length }
  }
  $more += "[drive_$($d.Name[0])]`r`n" + (($r.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join "`r`n") + "`r`n"
}
$txt = "[cats]`r`n" + (($res.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join "`r`n") + "`r`ntime=$(Get-Date -Format yyyyMMddHHmmss)`r`n" + $more
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'stockage.ini'), $txt)
