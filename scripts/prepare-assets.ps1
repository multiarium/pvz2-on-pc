param(
    [string]$SourcePath = "",
    [string]$SourceCommit = "2643c8f224520c4b1c7bd0864dbb06a5da283450"
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$SourceRepo = 'https://github.com/Manan2004/PvZ2-Gardendless-iOS.git'
$TempRepo = Join-Path $ProjectRoot '.game-source-temp'

if ([string]::IsNullOrWhiteSpace($SourcePath)) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Git is required to download the 0.16.31 game files.'
    }
    if (Test-Path $TempRepo) { Remove-Item -Recurse -Force $TempRepo }

    git clone --depth 1 --filter=blob:none --sparse $SourceRepo $TempRepo
    if ($LASTEXITCODE -ne 0) { throw 'Could not clone the game asset repository.' }

    git -C $TempRepo fetch --depth 1 origin $SourceCommit
    if ($LASTEXITCODE -ne 0) { throw 'Could not fetch the pinned 0.16.31 asset snapshot.' }

    git -C $TempRepo sparse-checkout set www
    if ($LASTEXITCODE -ne 0) { throw 'Could not enable sparse checkout for www.' }

    git -C $TempRepo checkout $SourceCommit
    if ($LASTEXITCODE -ne 0) { throw 'Could not check out the pinned 0.16.31 asset snapshot.' }

    $SourcePath = $TempRepo
}

$SourceWww = Join-Path (Resolve-Path $SourcePath) 'www'
$IndexHtml = Join-Path $SourceWww 'index.html'
if (-not (Test-Path $IndexHtml)) {
    throw "The source folder does not contain www/index.html: $SourcePath"
}

$IndexText = Get-Content -Raw -Path $IndexHtml
if ($IndexText -notmatch 'PvZ2 Gardendless Online \| 0\.16\.31') {
    throw 'The downloaded game files are not version 0.16.31. Refusing to package a different version.'
}

$DestinationWww = Join-Path $ProjectRoot 'www'
if (Test-Path $DestinationWww) { Remove-Item -Recurse -Force $DestinationWww }
Copy-Item -Recurse -Force $SourceWww $DestinationWww

# On desktop, prefer the lossless PNG representation when an atlas provides one.
# Cocos 3.8.4 otherwise prefers mobile ASTC/PKM/PVR variants whenever the GPU
# advertises support. Some Windows drivers expose compressed-format support but
# render particular mobile atlases incorrectly. PNG remains the fallback only
# when the source bundle actually includes it; compressed-only assets still work.
$EngineFiles = @(Get-ChildItem -Path (Join-Path $DestinationWww 'cocos-js') -Filter '_virtual_cc-*.js' -File)
if ($EngineFiles.Count -ne 1) {
    throw "Expected exactly one Cocos engine bundle, found $($EngineFiles.Count)."
}
$EngineBundlePath = $EngineFiles[0].FullName
$EngineBundleText = Get-Content -Raw -Path $EngineBundlePath
$TexturePreferenceOriginal = 'SUPPORT_TEXTURE_FORMATS:[".astc",".pkm",".pvr",".webp",".jpg",".jpeg",".bmp",".png"]'
$TexturePreferenceDesktop = 'SUPPORT_TEXTURE_FORMATS:[".png",".webp",".jpg",".jpeg",".bmp",".astc",".pkm",".pvr"]'
if (-not $EngineBundleText.Contains($TexturePreferenceOriginal)) {
    throw 'Could not locate the expected Cocos texture-format preference list.'
}
$EngineBundleText = $EngineBundleText.Replace($TexturePreferenceOriginal, $TexturePreferenceDesktop)
Set-Content -Path $EngineBundlePath -Value $EngineBundleText -Encoding UTF8


# The upstream iOS helper only partially disables its collection logic: levels
# with AutoCollectList=["sun"] could still collect suns. Gate the built-in list
# path too, while leaving non-sun items controlled by the normal setting.
$GameBundlePath = Join-Path $DestinationWww 'assets/main/index.js'
if (-not (Test-Path $GameBundlePath)) {
    throw 'The main Cocos game bundle is missing.'
}
$GameBundleText = Get-Content -Raw -Path $GameBundlePath
$AutoCollectOriginal = '((window.__autoCollectEnabled!==false&&this.collect()),b.AutoCollectList.includes(this.DroppingType))&&this.collect()'
$ManualSunCollect = '(window.__autoCollectEnabled===true&&this.DroppingType!=="sun"&&b.AutoCollectList.includes(this.DroppingType))&&this.collect()'
if (-not $GameBundleText.Contains($AutoCollectOriginal)) {
    throw 'Could not locate the expected 0.16.31 auto-collect code. Refusing to build with automatic sun collection.'
}
$GameBundleText = $GameBundleText.Replace($AutoCollectOriginal, $ManualSunCollect)
Set-Content -Path $GameBundlePath -Value $GameBundleText -Encoding UTF8

# Keep the Cocos page on a stable local HTTP origin.
$DesktopIndex = Join-Path $DestinationWww 'index.html'
$DesktopIndexText = Get-Content -Raw -Path $DesktopIndex
$DesktopIndexText = $DesktopIndexText.Replace(
    'base.href = origin + path;',
    "base.href = location.protocol === 'file:' ? './' : origin + path;"
)

# Manual sun/item collection is the default on Windows.
$DesktopIndexText = $DesktopIndexText.Replace(
    "window.__autoCollectEnabled = localStorage.getItem('pvzg_auto_collect') !== 'false';",
    "window.__autoCollectEnabled = localStorage.getItem('pvzg_auto_collect') === 'true';"
)

# A 1.0 DPR is a safer desktop default than the iOS port's 1.25 multiplier.
$DesktopIndexText = $DesktopIndexText.Replace(' : 1.25;', ' : 1.0;')

# Localize the settings modal.
$DesktopIndexText = $DesktopIndexText.Replace('iOS Settings & Performance', 'НАСТРОЙКИ ИГРЫ')
$DesktopIndexText = $DesktopIndexText.Replace('Customize gameplay helpers and graphics scaling.', 'Сбор предметов, качество изображения и совместимость текстур.')
$DesktopIndexText = $DesktopIndexText.Replace('Auto-Collect Items', 'Автоматический сбор')
$DesktopIndexText = $DesktopIndexText.Replace('Collects sun, coins, gems, plant food automatically', 'Автоматически подбирает монеты и бонусы; солнце собирается вручную')
$DesktopIndexText = $DesktopIndexText.Replace('Auto Fast-Forward', 'Автоускорение')
$DesktopIndexText = $DesktopIndexText.Replace('Resolution Scaling', 'КАЧЕСТВО ГРАФИКИ')
$DesktopIndexText = $DesktopIndexText.Replace('FPS Limit:', 'Лимит FPS:')
$DesktopIndexText = $DesktopIndexText.Replace('>Close</button>', '>ЗАКРЫТЬ</button>')
$DesktopIndexText = $DesktopIndexText.Replace('id="perf-opt-0" class="perf-opt-item" data-dpr="0.75"', 'id="perf-opt-0" class="perf-opt-item" data-dpr="0.75"')
$DesktopIndexText = $DesktopIndexText.Replace('⚡ Ultra Performance (0.75x)', '⚡ Производительность (0.75x)')
$DesktopIndexText = $DesktopIndexText.Replace('Fastest, zero lag. Best for 2018 iPad Pro & older chips.', 'Меньше нагрузка на видеокарту, но изображение мягче.')
$DesktopIndexText = $DesktopIndexText.Replace('id="perf-opt-1" class="perf-opt-item" data-dpr="0.85"', 'id="perf-opt-1" class="perf-opt-item" data-dpr="1.0"')
$DesktopIndexText = $DesktopIndexText.Replace('🏃 Smooth Performance (0.85x)', '⚖️ Сбалансированное (1.0x)')
$DesktopIndexText = $DesktopIndexText.Replace('Native asset match on iPad Pro, great battery.', 'Рекомендуемый режим для большинства компьютеров.')
$DesktopIndexText = $DesktopIndexText.Replace('id="perf-opt-2" class="perf-opt-item" data-dpr="1.0"', 'id="perf-opt-2" class="perf-opt-item" data-dpr="1.25"')
$DesktopIndexText = $DesktopIndexText.Replace('⚖️ Balanced Standard (1.0x)', '🎨 Высокое качество (1.25x)')
$DesktopIndexText = $DesktopIndexText.Replace('Standard 1:1 scaling for modern iPads & iPhones.', 'Более чёткая отрисовка при большей нагрузке.')
$DesktopIndexText = $DesktopIndexText.Replace('💎 High Resolution (1.5x)', '💎 Максимальное качество (1.5x)')
$DesktopIndexText = $DesktopIndexText.Replace('Retina sharpness for M-series iPads (M1/M2/M4).', 'Максимальная чёткость; может снизить FPS.')
$DesktopIndexText = $DesktopIndexText.Replace('⚡ Resolution Scaling', '⚡ КАЧЕСТВО ГРАФИКИ')
$DesktopIndexText = $DesktopIndexText.Replace('FPS Limit:', 'Лимит FPS:')

# Disable the iOS-only Markdown redirect in the native compatibility shim.
$PatchPath = Join-Path $DestinationWww 'tmpPatch.js'
if (Test-Path $PatchPath) {
    $PatchText = Get-Content -Raw -Path $PatchPath
    $PatchText = $PatchText.Replace('v0.16.26', 'v0.16.31').Replace('0.16.26', '0.16.31')

    $IosReadmeRedirect = "openMarkdownWindow: (filePath, title, tag) => window.open('https://github.com/Manan2004/PvZ2-Gardendless-iOS#readme', '_blank'),"
    $DesktopNoop = "openMarkdownWindow: (filePath, title, tag) => { console.info('[Desktop] Markdown helper disabled:', title || filePath || ''); return null; },"
    $PatchText = $PatchText.Replace($IosReadmeRedirect, $DesktopNoop)

    Set-Content -Path $PatchPath -Value $PatchText -Encoding UTF8
}

# Desktop-friendly main menu inspired by the first PvZ.
$DesktopMenuHtml = @'
<style id="desktop-menu-style">
  #desktop-menu-button {
    position: fixed !important; left: 14px !important; bottom: 14px !important;
    z-index: 100010 !important; display: flex !important; align-items: center !important;
    justify-content: center !important; width: 112px !important; height: 42px !important;
    padding: 0 14px !important; border: 3px ridge #e9c16c !important; border-radius: 9px !important;
    background: linear-gradient(#83bd36, #3f741d 55%, #2d5817) !important;
    color: #fff7ce !important; font: bold 15px Georgia, serif !important;
    letter-spacing: 1px !important; text-shadow: 1px 2px 2px #203b12 !important;
    box-shadow: 0 3px 8px #0009 !important; cursor: pointer !important; opacity: .96 !important;
  }
  #desktop-main-menu {
    position: fixed; inset: 0; z-index: 100020; display: flex;
    align-items: center; justify-content: center; padding: 20px;
    background: radial-gradient(ellipse at center, #172b14a8 0%, #071107ed 100%);
    font-family: Georgia, 'Times New Roman', serif;
  }
  #desktop-main-menu .pvz-panel {
    width: min(440px, 94vw); box-sizing: border-box; padding: 28px 30px 24px;
    text-align: center; color: #fff3c4; border: 8px ridge #d49a48; border-radius: 18px;
    background: repeating-linear-gradient(2deg, #8b5528 0px, #a76c35 8px, #75431f 16px, #925a2a 25px);
    box-shadow: 0 18px 55px #000b, inset 0 0 0 3px #4c2b17;
  }
  #desktop-main-menu .pvz-title {
    margin: 0 0 4px; color: #fff5c8; font: 900 34px Georgia, serif;
    letter-spacing: -1px; line-height: 1.05; text-shadow: 2px 3px 0 #31541d, 4px 5px 0 #3b2512;
  }
  #desktop-main-menu .pvz-subtitle {
    margin: 8px 0 22px; color: #f5d98d; font: bold 13px Arial, sans-serif;
    letter-spacing: 3px; text-shadow: 1px 2px #43250e;
  }
  #desktop-main-menu .pvz-menu-btn {
    display: block; width: 100%; margin: 10px auto; padding: 13px 18px;
    border: 3px ridge #e7c171; border-radius: 9px;
    background: linear-gradient(#8dbf3b, #558b25 55%, #37651b);
    color: #fff7d5; font: bold 19px Georgia, serif; letter-spacing: 1px;
    text-shadow: 1px 2px 2px #264013; box-shadow: 0 3px 6px #0008;
    cursor: pointer;
  }
  #desktop-main-menu .pvz-menu-btn:hover { filter: brightness(1.13); transform: translateY(-1px); }
  #desktop-main-menu .pvz-menu-btn:active { transform: translateY(1px); }
  #desktop-main-menu .pvz-menu-btn.exit { background: linear-gradient(#bd7a3d, #8e4a25 55%, #663018); }
  #desktop-main-menu .pvz-hint { margin: 18px 0 0; color: #f2dba9; font: 12px Arial, sans-serif; opacity: .9; }
  @media (max-width: 600px) {
    #desktop-main-menu .pvz-title { font-size: 27px; }
    #desktop-main-menu .pvz-panel { padding: 22px 18px; }
  }
</style>
<div id="desktop-main-menu" role="dialog" aria-modal="true" aria-label="Главное меню">
  <div class="pvz-panel">
    <h1 class="pvz-title">PLANTS vs. ZOMBIES</h1>
    <div class="pvz-subtitle">GARDENDLESS · 0.16.31</div>
    <button class="pvz-menu-btn" id="desktop-menu-play">ИГРАТЬ</button>
    <button class="pvz-menu-btn" id="desktop-menu-settings">НАСТРОЙКИ</button>
    <button class="pvz-menu-btn exit" id="desktop-menu-exit">ВЫЙТИ</button>
    <div class="pvz-hint">ESC — открыть/закрыть меню · F11 — полный экран</div>
  </div>
</div>
<script>
(function () {
  'use strict';
  var overlay = document.getElementById('desktop-main-menu');
  var oldGear = document.getElementById('perf-gear-btn');
  var menuButton = null;

  if (oldGear && oldGear.parentNode) {
    menuButton = oldGear.cloneNode(true);
    menuButton.id = 'desktop-menu-button';
    menuButton.textContent = '☰ МЕНЮ';
    menuButton.title = 'Открыть игровое меню';
    oldGear.parentNode.replaceChild(menuButton, oldGear);
  }

  function showMenu() { if (overlay) overlay.style.display = 'flex'; }
  function hideMenu() { if (overlay) overlay.style.display = 'none'; }

  if (menuButton) menuButton.addEventListener('click', showMenu);
  var play = document.getElementById('desktop-menu-play');
  var settings = document.getElementById('desktop-menu-settings');
  var exit = document.getElementById('desktop-menu-exit');

  if (play) play.addEventListener('click', hideMenu);
  if (settings) settings.addEventListener('click', function () {
    hideMenu();
    if (typeof window.__togglePerfModal === 'function') window.__togglePerfModal();
  });
  if (exit) exit.addEventListener('click', function () {
    if (window.desktopApp && typeof window.desktopApp.quit === 'function') window.desktopApp.quit();
    else window.close();
  });

  if (overlay) overlay.addEventListener('click', function (event) {
    if (event.target === overlay) hideMenu();
  });

  document.addEventListener('keydown', function (event) {
    if (event.key !== 'Escape') return;
    var settingsModal = document.getElementById('perf-modal');
    if (settingsModal && settingsModal.style.display === 'flex') {
      settingsModal.style.display = 'none';
    } else if (overlay && overlay.style.display === 'flex') {
      hideMenu();
    } else {
      showMenu();
    }
  }, true);
})();
</script>
'@


$SavedFpsScript = @'
<script id="desktop-saved-fps">
(function () {
  'use strict';
  var savedFps = Number(localStorage.getItem('pvzg_perf_fps') || '60');
  if ([30, 60, 120].indexOf(savedFps) < 0) savedFps = 60;
  var attempts = 0;
  var timer = setInterval(function () {
    attempts += 1;
    try {
      if (window.cc && window.cc.game && typeof window.cc.game.setFrameRate === 'function') {
        window.cc.game.setFrameRate(savedFps);
        console.info('[Desktop Graphics] Saved FPS limit applied:', savedFps);
        clearInterval(timer);
        return;
      }
    } catch (error) {
      console.warn('[Desktop Graphics] Could not apply saved FPS limit:', error);
    }
    if (attempts >= 120) clearInterval(timer);
  }, 250);
})();
</script>
'@

$DesktopIndexText = $DesktopIndexText.Replace('</body>', $SavedFpsScript + [Environment]::NewLine + $DesktopMenuHtml + [Environment]::NewLine + '</body>')
Set-Content -Path $DesktopIndex -Value $DesktopIndexText -Encoding UTF8

# Shorten the Cocos decorative splash pause from 2 seconds to 0.5 seconds.
$SettingsPath = Join-Path $DestinationWww 'src/settings.json'
if (Test-Path $SettingsPath) {
    $SettingsText = Get-Content -Raw -Path $SettingsPath
    $SettingsText = $SettingsText.Replace('"totalTime":2000', '"totalTime":500')
    Set-Content -Path $SettingsPath -Value $SettingsText -Encoding UTF8
}

Write-Host 'Game files for PvZ2 Gardendless 0.16.31 are ready in ./www'
