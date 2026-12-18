#!/usr/bin/env bash
set -euo pipefail
rm -rf /Applications/MailtoClip.app
cp -R build/MailtoClip.app /Applications/
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f /Applications/MailtoClip.app
echo "Installed. Now set it as the default email app (see README)."
