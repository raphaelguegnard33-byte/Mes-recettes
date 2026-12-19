# Installe le serveur MCP « gemini-images » dans l'application Claude pour Windows.
# Lancement depuis cmd :
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/raphaelguegnard33-byte/Mes-recettes/claude/quirky-wright-j45muu/mcp/installer-gemini-mcp.ps1 | iex"

$ErrorActionPreference = 'Stop'
# Évite un défaut de Windows PowerShell 5.1 qui déforme les listes en JSON.
Remove-TypeData System.Array -ErrorAction SilentlyContinue
$SOURCE = 'https://raw.githubusercontent.com/raphaelguegnard33-byte/Mes-recettes/claude/quirky-wright-j45muu/mcp/gemini-images.mjs'

function Etape($t) { Write-Host ""; Write-Host "==> $t" -ForegroundColor Cyan }
function Ok($t)    { Write-Host "    OK : $t" -ForegroundColor Green }
function Info($t)  { Write-Host "    $t" }

function Ecrire-Json($chemin, $objet) {
  $json = $objet | ConvertTo-Json -Depth 20
  [IO.File]::WriteAllText($chemin, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Proprietes($obj) {
  $h = [ordered]@{}
  if ($obj) { foreach ($p in $obj.PSObject.Properties) { $h[$p.Name] = $p.Value } }
  return $h
}

try {
  # 1. Node.js ---------------------------------------------------------------
  Etape "Vérification de Node.js"
  $node = Get-Command node -ErrorAction SilentlyContinue
  if (-not $node) {
    Info "Node.js absent : installation avec winget..."
    winget install -e --id OpenJS.NodeJS.LTS --accept-source-agreements --accept-package-agreements | Out-Host
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    $node = Get-Command node -ErrorAction SilentlyContinue
    if (-not $node -and (Test-Path "$env:ProgramFiles\nodejs\node.exe")) { $node = Get-Item "$env:ProgramFiles\nodejs\node.exe" }
    if (-not $node) { throw "Impossible d'installer Node.js. Installez-le depuis nodejs.org puis relancez ce script." }
  }
  $nodePath = if ($node.Source) { $node.Source } else { $node.FullName }
  Ok "Node.js : $nodePath"

  # 2. Serveur MCP -------------------------------------------------------------
  Etape "Téléchargement du serveur gemini-images"
  $dossierMcp = Join-Path $env:USERPROFILE 'mcp'
  New-Item -ItemType Directory -Force -Path $dossierMcp | Out-Null
  $serveur = Join-Path $dossierMcp 'gemini-images.mjs'
  Invoke-WebRequest -UseBasicParsing -Uri $SOURCE -OutFile $serveur
  Ok $serveur

  # 3. Clé Gemini --------------------------------------------------------------
  Etape "Clé API Gemini"
  $cle = $null
  $claudeJson = Join-Path $env:USERPROFILE '.claude.json'
  if (Test-Path $claudeJson) {
    try {
      $cfg = Get-Content $claudeJson -Raw -Encoding UTF8 | ConvertFrom-Json
      $cle = $cfg.mcpServers.'gemini-images'.env.GEMINI_API_KEY
    } catch { }
  }
  if ($cle) {
    Ok "Clé reprise de votre installation Claude Code (terminal)."
  } else {
    $sec = Read-Host "    Collez votre clé Gemini puis Entrée (elle ne s'affiche pas)" -AsSecureString
    $cle = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    if (-not $cle) { throw "Aucune clé saisie." }
  }

  # 4. Test du serveur ---------------------------------------------------------
  Etape "Test du serveur"
  $init = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
  $sortie = $init | & $nodePath $serveur 2>&1 | Select-Object -First 1
  if ("$sortie" -notmatch 'gemini-images') { throw "Le serveur ne répond pas correctement : $sortie" }
  Ok "Le serveur démarre."

  # 5. Configuration de l'application Claude ----------------------------------
  Etape "Configuration de l'application Claude"
  $dossiers = @()
  Get-ChildItem -Directory -Path (Join-Path $env:LOCALAPPDATA 'Packages') -Filter 'Claude_*' -ErrorAction SilentlyContinue |
    ForEach-Object { $dossiers += (Join-Path $_.FullName 'LocalCache\Roaming\Claude') }
  if (Test-Path (Join-Path $env:APPDATA 'Claude')) { $dossiers += (Join-Path $env:APPDATA 'Claude') }
  if ($dossiers.Count -eq 0) { $dossiers += (Join-Path $env:APPDATA 'Claude') }

  $images = [Environment]::GetFolderPath('MyPictures')
  if (-not $images) { $images = Join-Path $env:USERPROFILE 'Pictures' }
  $dossierImages = Join-Path $images 'Gemini'
  $entree = [ordered]@{
    command = $nodePath
    args    = @($serveur)
    env     = [ordered]@{ GEMINI_API_KEY = $cle; GEMINI_IMAGES_DIR = $dossierImages }
  }

  foreach ($d in $dossiers) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    $fichier = Join-Path $d 'claude_desktop_config.json'
    $racine = [ordered]@{}
    if (Test-Path $fichier) {
      $contenu = Get-Content $fichier -Raw -Encoding UTF8
      Copy-Item $fichier "$fichier.sauvegarde-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
      if ($contenu -and $contenu.Trim()) { $racine = Proprietes ($contenu | ConvertFrom-Json) }
    }
    $serveurs = Proprietes $racine['mcpServers']
    $serveurs['gemini-images'] = $entree
    $racine['mcpServers'] = $serveurs
    Ecrire-Json $fichier $racine
    Ok $fichier
  }

  # 6. Redémarrage de Claude ---------------------------------------------------
  Etape "Redémarrage de l'application Claude"
  $app = $null
  if ($env:OS -eq 'Windows_NT') {
    # Ferme seulement l'application Claude (fenêtres), pas Claude Code dans un terminal.
    $appli = Get-Process -Name 'Claude' -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path -notmatch '\\\.local\\bin\\' }
    $appli | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    try { $app = Get-StartApps -ErrorAction Stop | Where-Object { $_.Name -eq 'Claude' } | Select-Object -First 1 } catch { }
  }
  if ($app) { Start-Process "shell:AppsFolder\$($app.AppID)"; Ok "Claude relancé." }
  else { Info "Quittez Claude (clic droit sur son icône près de l'horloge > Quitter) puis relancez-le." }

  Write-Host ""
  Write-Host "TERMINÉ ! Dans Claude, ouvrez une nouvelle conversation et écrivez :" -ForegroundColor Green
  Write-Host "    Crée une image d'un tiramisu" -ForegroundColor Green
  Write-Host "Les images sont aussi enregistrées dans : $dossierImages"
} catch {
  Write-Host ""
  Write-Host "ERREUR : $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Faites une capture de cette fenêtre (sans clé visible) et envoyez-la à Claude."
}
