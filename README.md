<div align="center">
<br/>

<!-- Add an icon here once there is one in the repo, e.g. assets/icon.png:
<img src="assets/icon.png" width="160" alt="BHTTR icon">
-->

# BHTikTok Reborn

### A free, open-source TikTok tweak that's kept up to date

<br/>

[![TikTok](https://img.shields.io/badge/TikTok-48.1.0-ff0050?style=for-the-badge&labelColor=0d1117&logo=tiktok&logoColor=white)](#compatibility)
[![Release](https://img.shields.io/github/v/release/pisknk/BHTTR?style=for-the-badge&labelColor=0d1117&color=25f4ee&label=release)](https://github.com/pisknk/BHTTR/releases/latest)
[![iOS](https://img.shields.io/badge/iOS-15.0%2B-white?style=for-the-badge&labelColor=0d1117&logo=apple&logoColor=white)](#compatibility)
[![Downloads](https://img.shields.io/github/downloads/pisknk/BHTTR/total?style=for-the-badge&labelColor=0d1117&color=white)](https://github.com/pisknk/BHTTR/releases)

[**Features**](#features) · [**Install**](#install) · [**Settings**](#opening-the-settings) · [**Diagnostics**](#diagnostics) · [**Build**](#building-from-source) · [**Report a bug**](REPORTING_BUGS.md) · [**Credits**](#credits) · [**Disclaimer**](#disclaimer)

</div>

> [!IMPORTANT]
> BHTTR is an independent project. It is not affiliated with, endorsed by or connected to TikTok or ByteDance.

> [!NOTE]
> **BHTTR is updated about once a month or every two months.** I rarely use TikTok anymore (mostly just for one group chat), so updates don't follow every TikTok release. If a new TikTok version breaks something, the fix will land in the next update. Until then, staying on the [tested TikTok version](#compatibility) is the safest choice. Found a bug? See [Reporting a bug](REPORTING_BUGS.md).

### Paid TikTok tweaks keep getting more expensive, and the free ones are getting old and breaking with every TikTok update. BHTTR picks up where [BHTikTok](https://github.com/BandarHL/BHTikTok) and BHTikTok++ left off: free and open source.

---

<div align="center">
<h1><a id="features"></a>Features</h1>
</div>

<table>
<tr>
<td width="50%" valign="top">

#### Feed
- **No ads**
- **Hide Shop, AI-slop and already-watched videos from For You**
- **Skip the splash ad**
- **No LIVE from the feed**
- **Skip recommendations**
- **No sensitive-content cover or warnings**
- **Show usernames instead of the display name**
- **Upload region and creator country**
- **Exact counts** - 1,234,567 instead of 1.2M
- **Always visible and draggable progress bar**
- **Show/hide UI button**
- **Transparent comments**, **disable pull-to-refresh**
- **Replace Shop with Friends in the tab bar**
- **Custom LIVE button action**

#### Playback
- **Auto play next** and **stop looping**
- **Persistent playback speed**
- **Resume where you left off** on longer videos

#### Downloads
- **Videos, HD videos, photos and music**
- **Remove watermark**
- **Copy the description, video link or music link**
- **Offline videos limit**

</td>
<td width="50%" valign="top">

#### Privacy & Ghost Mode
- **No read receipts** or **typing indicator** in DMs
- **Hide story views** and **profile views**
- **Turn off telemetry**
- **Clean share links**
- **Bypass screenshot detection**
- **App Lock**

#### Profile
- **Save profile pictures** and **copy profile info**
- **Video like counts, upload dates and video count** on profiles
- **Extended bio** - up to 222 characters
- **Fake follower/following counts and verified badge** (only on your device)

#### Interactions
- **Confirm likes, comment likes, comment dislikes and follows** 
- **Comment filter** - hide comments containing your keywords
- **Extended comments** - up to 500 characters
- **Always upload in HD**
- **Open links in Safari**

#### Region
- **Region spoofing**
- **Time zone and locale spoof**
- **Official region change**

#### Labs & Developer
- **Labs** - override TikTok's A/B flags (e.g. new UI experiments)
- **Diagnostics and Test Mode** - see [Diagnostics](#diagnostics)
- **FLEX** support for developers

</td>
</tr>
</table>

---

<div align="center">
<h1><a id="install"></a>Install</h1>

<a href="https://github.com/pisknk/BHTTR/releases/latest"><img src="https://img.shields.io/badge/Download-Latest%20release-25f4ee?style=for-the-badge&labelColor=0d1117&logo=github&logoColor=white" height="40" alt="Download the latest release"></a>

</div>

<br/>

| Your setup | File | How to install |
| :-- | :-- | :-- |
| **Rootless jailbreak**<br/><sub>Dopamine, palera1n</sub> | `*_iphoneos-arm64.deb` | Open it in Sileo, Zebra or Filza |
| **Rootful jailbreak**<br/><sub>palera1n rootful, checkra1n</sub> | `*_iphoneos-arm.deb` | Open it in Sileo, Zebra or Filza |
| **Roothide jailbreak** | `*_iphoneos-arm64e.deb` | Open it in Sileo, Zebra or Filza |
| **TrollStore** | `BHTikTok.dylib` | Inject it with [TrollFools](https://github.com/Lessica/TrollFools) (needs ElleKit) |
| **No jailbreak** | `BHTikTok-sideload.dylib` | Inject it into a decrypted TikTok IPA with Sideloadly, ESign or Feather |

<sub>Want changes before the next release? Every push to <code>main</code> also builds in [GitHub Actions](https://github.com/pisknk/BHTTR/actions/workflows/build.yml) as the <code>bhtiktok-package</code> artifact. Those builds are untested.</sub>

<a id="compatibility"></a>
> [!NOTE]
> Tested against **TikTok 48.1.0** on iOS 15.0 and later. Other TikTok versions may work, but some hooks can stop attaching when TikTok renames things. Run the [Hook Health Check](#diagnostics) to see which ones still match.

---

<div align="center">
<h1><a id="opening-the-settings"></a>Opening the settings</h1>
</div>

- TikTok → **Profile** → ☰ → **Settings and privacy** → **Account** → **BHTikTok++ settings** (top row)

---

<div align="center">
<h1><a id="diagnostics"></a>Diagnostics</h1>

On-device tools for checking the tweak against a new TikTok version, without a decrypted IPA.<br/>
Find them in <b>BHTikTok++ settings → Developer</b>. Each one saves a text report and opens the share sheet.<br/>
Filing a bug? Attach the <b>Hook Health Check</b> and <b>Test Mode Report</b>, as described in <a href="REPORTING_BUGS.md">Reporting a bug</a>.
</div>

<br/>

<details>
<summary><b>Test Mode</b>: try every feature in one launch</summary>
<br/>

1. Turn on **Test Mode on Next Launch**.
2. Fully close TikTok and open it again. For that one launch every setting reads as on, except App Lock, region spoofing and time zone spoofing, which keep your saved values. Your saved settings don't change.
3. Use the feed, profiles, comments, stories and LIVE for a minute.
4. Export the **Test Mode Report**. It lists every hook as *fired* (with a call count), *attached but never fired* or *not attached*, plus notes from features such as the feed filter, region spoofing and usernames.

Test Mode turns itself off on the next launch.
</details>

<details>
<summary><b>Hook Health Check</b> and other reports</summary>
<br/>

- **Hook Health Check**: which hooks in `Tweak.x` still find their class and method in the installed TikTok. The list is generated from `Tweak.x` at build time by `tools/gen_hook_manifest.pl`.
- **Region Report**: what the system and TikTok's region APIs return right now.
- **Snapshot a Screen**: the view controller tree and full view hierarchy of any screen.
- **Export Tab Bar Report**: tab bar views plus the tab bar, Shop and Friends classes.
- **Search Classes / Search Methods / Export All Class Names**: class-dump style output from TikTok's own binaries.
</details>

---

<div align="center">
<h1><a id="building-from-source"></a>Building from source</h1>

<p><sub>Needs <a href="https://theos.dev">Theos</a> and an iOS 16.5 SDK</sub></p>
</div>

```sh
# rootless .deb (arm64 + arm64e)
make package THEOS_PACKAGE_SCHEME=rootless FINALPACKAGE=1 ARCHS="arm64 arm64e"

# rootful .deb (arm64)
make package FINALPACKAGE=1 ARCHS="arm64"
```

The [build workflow](.github/workflows/build.yml) shows the exact commands for every variant, including roothide and the sideload dylib.

---

<div align="center">
<h1><a id="credits"></a>Credits</h1>
</div>

<table>
<thead>
<tr>
<th align="center">Project</th>
<th align="center">Contribution</th>
</tr>
</thead>
<tbody>
<tr>
<td><a href="https://github.com/BandarHL/BHTikTok">BHTikTok</a></td>
<td>The original tweak by BandarHelal that BHTTR is built on</td>
</tr>
<tr>
<td>BHTikTok++</td>
<td>Raul Saeed's continuation, including the settings screens</td>
</tr>
<tr>
<td><a href="https://github.com/JonasGessner/JGProgressHUD">JGProgressHUD</a></td>
<td>Download progress HUD</td>
</tr>
<tr>
<td><a href="https://github.com/PoomSmart/FLEXing">FLEXing</a></td>
<td>FLEX integration for developers</td>
</tr>
<tr>
<td><a href="https://github.com/theos/theos">Theos</a></td>
<td>Build system</td>
</tr>
</tbody>
</table>

<div align="center">

### Thanks to everyone who contributed

<a href="https://github.com/pisknk/BHTTR/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=pisknk/BHTTR" alt="Contributors">
</a>

</div>

---

<div align="center">
<h1><a id="disclaimer"></a>Disclaimer</h1>
</div>

- **Not affiliated with TikTok.** TikTok is a trademark of ByteDance Ltd. BHTTR is an independent project with no connection to either.
- **Updates come monthly or bi-monthly.** BHTTR isn't updated for every TikTok release, so a new TikTok version can break features until the next update.
- **Use at your own risk.** Modifying the TikTok app may go against TikTok's Terms of Service and could affect your account.
- **No content is hosted here.** Downloads come from TikTok's own servers, and HD downloads go through a third-party service (tikwm.com) that receives the video's ID. BHTTR asks before the first HD download.
- **Spoofed values are local.** Fake counts and badges only change what you see on your own device, and region spoofing doesn't guarantee what TikTok's servers decide.

---

<div align="center">

**Developed by [Neil Bayron (pisknk)](https://github.com/pisknk) 🧿**

</div>
