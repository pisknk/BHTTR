<div align="center">

# Reporting a bug

### Help fix it faster: a good report saves a lot of guessing

</div>

> [!NOTE]
> BHTTR is updated about once a month or every two months, so a fix may take until the next update. A clear report with the right files makes sure it's in that update.

---

## Before you report

1. **Check that the bug comes from BHTTR.** Turn the feature off in BHTikTok++ settings and see whether the problem goes away. If it still happens with the feature off, it may be TikTok itself.
2. **Check your TikTok version.** The README lists the [tested TikTok version](README.md#compatibility). Newer TikTok versions often rename things, which can break hooks until the next update.
3. **Search the [Issues tab](https://github.com/pisknk/BHTTR/issues)** for the same problem. If someone already reported it, add your details and files there instead of opening a new issue.

---

## Collect the reports

BHTTR has two on-device reports that show exactly what's working in your copy of TikTok. Every bug report needs both.

Open the settings first: TikTok → **Profile** → ☰ → **Settings and privacy** → **Account** → **BHTikTok++ settings**, or **long-press with three fingers** anywhere in TikTok.

### 1. Hook Health Check

Shows which of BHTTR's hooks still find their class and method in your TikTok version.

1. Go to **Developer** → **Health** → **Hook Health Check**.
2. The share sheet opens with **`BHTTR-hook-health.txt`**. Save it to Files.

### 2. Test Mode Report

Shows which hooks actually ran while you used TikTok, how many times, and what features like the feed filter, usernames and region spoofing did.

1. Go to **Developer** → **Test Mode** and turn on **Test Mode on Next Launch**.
2. **Fully close TikTok** (swipe it away in the app switcher) and open it again.<br/>
   For this one launch every setting reads as on, except App Lock, region spoofing and time zone spoofing, which keep your saved values. Your saved settings don't change.
3. **Reproduce the bug.** Go to the screen where it happens and do what triggers it. Then use the feed, a profile and the comments for about a minute.
4. Go back to **Developer** → **Test Mode** → **Test Mode Report**.
5. The share sheet opens with **`BHTTR-test-mode.txt`**. Save it to Files.

Test Mode turns itself off the next time TikTok starts.

> [!TIP]
> If the bug is about **region spoofing**, also attach the **Region Report** (**Developer** → **Health** → **Region Report**, saved as `BHTTR-region.txt`).<br/>
> If it's about **something on screen** (a button missing, a label in the wrong place), a screenshot or screen recording helps a lot too.

> [!WARNING]
> Issues are public. Open each `.txt` file and remove anything you don't want to share before attaching it. The Test Mode Report can include names of accounts you saw and links you copied, and the Region Report shows your device's region settings.

---

## Open the issue

1. Go to the **[Issues tab](https://github.com/pisknk/BHTTR/issues)**, click **New issue** and choose **Bug report**.
2. Give it a short title that names the feature, for example *"[Bug] Hide Story Views: story still shows me as a viewer"*.
3. Fill in the form. **Drag the `.txt` files into the Reports box** to attach them. GitHub uploads them for you.
4. Click **Create**.

If you open a blank issue instead, copy the template below into the description.

---

## Template

```markdown
### What happened
<!-- What went wrong, in a sentence or two. -->

### What should have happened
<!-- What you expected instead. -->

### Steps to reproduce
1.
2.
3.

### Feature
<!-- The BHTTR setting involved, e.g. "Hide Videos You've Seen". -->

### Does it happen with that feature turned off?
<!-- Yes / No -->

### Versions
- BHTTR version:        <!-- e.g. 1.9 -->
- TikTok version:       <!-- first lines of either report, e.g. 48.1.0 (481032) -->
- iOS version:          <!-- e.g. iOS 18.2 -->
- Device:               <!-- e.g. iPhone 15 Pro -->

### How BHTTR is installed
<!-- Pick one -->
- [ ] Rootless jailbreak (.deb)
- [ ] Rootful jailbreak (.deb)
- [ ] Roothide jailbreak (.deb)
- [ ] TrollStore (TrollFools + BHTikTok.dylib)
- [ ] Sideloaded IPA (BHTikTok-sideload.dylib)

### Reports
<!-- Drag the files here. Both are required. -->
- [ ] BHTTR-hook-health.txt
- [ ] BHTTR-test-mode.txt
- [ ] BHTTR-region.txt (region bugs only)

### Screenshots or recordings
<!-- Optional, but very helpful for anything visual. -->

### Anything else
<!-- Other tweaks installed, when it started, anything you already tried. -->
```

---

<div align="center">

Without the Hook Health Check and Test Mode Report, most bugs can't be tracked down.<br/>
**Thank you for helping make BHTTR better.**

</div>
