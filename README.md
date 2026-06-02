# YouLyPlus for TIDAL iOS

Apple Music-style synced lyrics for TIDAL's iOS app. A runtime tweak that fetches lyrics from external sources (LyricsPlus/KPoe, LRCLIB, Radiant) when TIDAL doesn't have them, with translation and romanization support.

## Features

| Feature | Description |
|---------|-------------|
| **External Lyrics** | Fetches from 4 LyricsPlus mirrors + LRCLIB + 2 Radiant endpoints |
| **Translation** | Google Translate integration for 20+ languages |
| **Romanization** | Automatic romanization for CJK, Cyrillic, Arabic, Hebrew, Thai |
| **Purple UI Theme** | Apple Music-style vivid purple lyrics with glow effects |
| **Word-by-Word Sync** | Supports word-level sync from LyricsPlus sources |
| **No Substrate** | Pure Objective-C runtime swizzling, self-contained |
| **iOS 15+ Support** | Targets iOS 15.0+ (arm64) |

## Architecture

```
YouLyPlus.dylib
|
+-- Constructor (YouLyPlusInit)
|   +-- Registers for WMPLyricsChangedNotification
|   +-- Installs global UI hooks
|   +-- Scans & hooks TIDAL-specific classes
|
+-- UI Hooks
|   +-- UILabel setTextColor: -> Purple for lyrics
|   +-- UIButton setTintColor: -> Purple for lyrics button
|   +-- UICollectionViewCell setSelected: -> Scale animation
|   +-- Generic viewDidLoad/layoutSubviews for lyrics classes
|
+-- Network Layer
|   +-- NSURLSession interception for TIDAL lyrics API
|   +-- LyricsPlus/KPoe (4 mirrors with fallback)
|   +-- Radiant Lyrics (Atomix + Kineticsand)
|   +-- LRCLIB (exact match + search fallback)
|
+-- Parsers
|   +-- LyricsPlus JSON format
|   +-- Radiant JSON format
|   +-- LRCLIB LRC/syncedLyrics format
|   +-- TIDAL native format converter
|
+-- Translation Service
|   +-- Google Translate API (free endpoint)
|   +-- In-memory LRU cache
|   +-- Batch processing with rate limiting
|
+-- Romanization Service
|   +-- Script detection (CJK, Cyrillic, Arabic, etc.)
|   +-- Google Translate romanization endpoint
```

## TIDAL Internal Classes (from binary analysis)

| Class | Purpose |
|-------|---------|
| `_TtC4WiMP11LyricsScene` | Main lyrics view controller |
| `_TtC4WiMP13LyricsService` | Lyrics fetching service |
| `_TtC4WiMP24LyricsCollectionViewCell` | Individual lyric line cell |
| `_TtC4WiMP34LyricsFooterCollectionReusableView` | Lyrics footer |
| `WMPLyricsChangedNotification` | Lyrics changed notification |

## Building

### Requirements
- macOS with Xcode Command Line Tools
- [Theos](https://github.com/theos/theos) installed
- iOS SDK (iPhoneOS 16.5+ recommended)

### Build Steps

```bash
# 1. Install Theos (if not already installed)
bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)"

# 2. Download iOS SDK
cd $THEOS/sdks
curl -LO https://github.com/theos/sdks/releases/download/master-146e41f/iPhoneOS16.5.sdk.tar.xz
tar xf iPhoneOS16.5.sdk.tar.xz

# 3. Build the tweak
cd YouLyPlusTweak
export THEOS=~/theos
make package FINALPACKAGE=1

# 4. The .deb package will be in the packages/ directory
```

## Installation

### Method 1: TrollStore (Recommended for jailed devices)
1. Extract the TIDAL .ipa
2. Inject the dylib using insert_dylib:
```bash
insert_dylib --strip-codesig --all-yes @rpath/YouLyPlus.dylib Payload/TIDAL.app/TIDAL
```
3. Copy YouLyPlus.dylib to Payload/TIDAL.app/Frameworks/
4. Repackage and install with TrollStore

### Method 2: Jailbreak (Dopamine/unc0ver/XinaA15)
1. Install the .deb package
2. Respring
3. Open TIDAL and enjoy enhanced lyrics

### Method 3: Sideloading (AltStore/SideStore)
1. Build the tweak
2. Use a tool like ESign or GBox to inject the dylib into TIDAL

## External API Sources

| Source | Endpoint | Description |
|--------|----------|-------------|
| LyricsPlus | lyricsplus.binimum.org | Primary mirror |
| LyricsPlus | lyricsplus-seven.vercel.app | Vercel mirror |
| LyricsPlus | lyricsplus.prjktla.workers.dev | Cloudflare Workers |
| LyricsPlus | lyrics-plus-backend.vercel.app | Legacy backend |
| LRCLIB | lrclib.net | Open lyrics database |
| Radiant | api.atomix.one | Atomix lyrics API |
| Radiant | rl-api.kineticsand.net | Kineticsand mirror |
| Translate | translate.googleapis.com | Google Translate |

## Purple Color Palette

| Role | Color | Hex |
|------|-------|-----|
| Active line | Vivid purple | `#A855F7` |
| Highlight | Light purple | `#C084FC` |
| Dim line | Dark purple (60%) | `rgba(126,34,206,0.6)` |
| Glow effect | Purple (40%) | `rgba(168,85,247,0.4)` |
| Background tint | Purple (12%) | `rgba(168,85,247,0.12)` |

## License

This project is for educational and research purposes. Use at your own risk.

## Credits

- Inspired by the YouLy+ userscript for TIDAL Web Player
- TIDAL class names extracted from TIDAL iOS v2.148.2 binary analysis
- PurpleLyrics reference: TIDALiOSPurpleLyrics by meowxo444
