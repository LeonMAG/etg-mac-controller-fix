# Security policy

The installer changes files inside the game and adds native code that runs inside it, so we take security reports seriously.

## Supported versions

Only the latest commit on `main` is supported. Fixes are not backported.

## What counts as a security issue

For example:

- `install.sh`, `uninstall.sh` or another script that can write, delete or run something outside the game folder and this repository's `build/` folder
- A way for a crafted game file, settings file or controller name to make the mod, the patcher or the developer tools run code or write files
- A build step that downloads or runs something it shouldn't
- `scripts/diagnose.sh` revealing personal information it says it hides

Bugs that only stop the mod or the game from working are ordinary bugs: please report them with the **Bug report** issue form.

## Reporting a vulnerability

Please don't report vulnerabilities in public issues.

1. Use GitHub's private vulnerability reporting: **Security** tab → **Report a vulnerability**.
2. If that option isn't available, open an issue that says you have a security report, without any details, and the maintainer will arrange a private channel.

Include what you found, how to reproduce it, and what an attacker could do with it. You can expect a first reply within a week. Once a fix is released, we'll credit you in the changelog unless you'd rather stay anonymous.
