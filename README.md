# Mini Josh

A little guy who lives on your desktop. He walks around, talks, tells you what is slowing your computer down, and helps you close what you're not using.

![Mini Josh](docs/preview.png)

## Install on a Mac (macOS 12 or newer)

Open **Terminal**, paste this and press Enter:

```
curl -fsSL https://raw.githubusercontent.com/JOSH-MOTION/MiniJosh/main/get.sh | bash
```

If it asks for Apple's Command Line Tools, click **Install**, wait for it to finish, then paste the line again.

## Install on Windows (10 or 11)

1. [Download Mini Josh for Windows](https://github.com/JOSH-MOTION/MiniJosh/raw/main/downloads/Mini-Josh-Windows.zip)
2. Right-click the zip and choose **Extract All**.
3. Open the new folder and double-click **install.bat**. If Windows warns you, choose **More info**, then **Run anyway**.

## Updates

He checks for a new version a few times a day and asks before installing it. You can also right-click him and choose **Check for updates**.

## Refresh

Right-click him and choose **Refresh**. He closes the apps you haven't touched for 10 minutes, after showing you which ones. He never closes anything by force.

## Privacy

He sees the name of the app in front of you. On Windows he also checks a browser's window title for a video site such as YouTube. Nothing he sees or records leaves your computer. The only thing he does online is fetch updates from this page.

## Making a release

Change the code in `mac/` or `windows/`, then:

```
python3 release.py <next number> "What's new, in one or two sentences."
git add -A && git commit -m "Version <number>" && git push
```
