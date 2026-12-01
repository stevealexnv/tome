# Publishes the built installer as a GitHub Release (tag v<version>), which
# is what Tome's "a newer Tome is out" check reads. Run build.ps1 first, and
# push main first: the tag is made on GitHub at the pushed commit.
#   powershell -ExecutionPolicy Bypass -File installer\publish.ps1
# Needs the GitHub CLI, signed in (gh auth login), and a public repository.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

$version = (Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
$appInfo = Get-Content (Join-Path $root 'lib\app_info.dart') -Raw
if ($appInfo -notmatch "appVersion = '$([regex]::Escape($version))'") { throw "lib/app_info.dart appVersion doesn't match pubspec.yaml version $version" }
$installer = Join-Path $root "installer\Output\Tome-Setup-$version.exe"
if (-not (Test-Path $installer)) { throw "No installer for ${version}: run installer\build.ps1 first." }

Push-Location $root
# gh and git write normal messages to stderr ("release not found"), which
# Windows PowerShell 5.1 would turn into errors: check exit codes instead.
$ErrorActionPreference = 'Continue'
try {
  if (git status --porcelain --untracked-files=no -- lib pubspec.yaml) { throw 'Uncommitted changes in lib/ or pubspec.yaml: commit and push first.' }
  git fetch --quiet origin
  if ($LASTEXITCODE -ne 0) { throw 'git fetch failed.' }
  if ((git rev-parse HEAD) -ne (git rev-parse origin/main)) { throw 'HEAD is not origin/main: push (or check out main) first.' }
  $tag = "v$version"
  gh release view $tag 2>&1 | Out-Null
  if ($LASTEXITCODE -eq 0) { throw "Release $tag already exists." }

  # Notes: the commit titles since the previous release.
  $previous = (gh release list --limit 1 --json tagName --jq '.[0].tagName' 2>$null)
  $range = if ($previous) { "$previous..HEAD" } else { 'HEAD' }
  $titles = git log $range --no-merges --format='- %s' | Where-Object { $_ -notmatch '^- Version ' } | Select-Object -First 40
  $notes = @(
    "Download **Tome-Setup-$version.exe** (or Tome-Setup.exe, the same file) below and run it. It updates an existing install and keeps your settings.",
    '',
    'Windows SmartScreen may warn the first time ("unrecognized app"): the installer is not code-signed. Choose More info, then Run anyway.',
    '',
    $(if ($previous) { "Changes since ${previous}:" } else { 'Changes:' })
  )
  $notes = ($notes + @($titles)) -join "`n"
  $notesFile = New-TemporaryFile
  # UTF-8 without a byte order mark: GitHub would show the BOM as text.
  [IO.File]::WriteAllText($notesFile, $notes, (New-Object Text.UTF8Encoding $false))
  # The same installer again as Tome-Setup.exe: the web page's Download button
  # links to releases/latest/download/Tome-Setup.exe, which needs a name that
  # stays the same in every release.
  $stable = Join-Path ([IO.Path]::GetTempPath()) 'Tome-Setup.exe'
  Copy-Item $installer $stable -Force
  gh release create $tag $installer $stable --title "Tome $version" --notes-file $notesFile --target main
  if ($LASTEXITCODE -ne 0) { throw 'gh release create failed.' }
  Remove-Item $notesFile, $stable
  "Published $tag"
} finally {
  Pop-Location
}
