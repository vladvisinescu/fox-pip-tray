# Releasing Fox PiP Tray

Use an Apple silicon Mac with Xcode Command Line Tools, Homebrew and GitHub CLI. Run `gh auth status` and check for write access to both `vladvisinescu/fox-pip-tray` and `vladvisinescu/homebrew-tap`. Keep credentials outside the checkout.

1. Update both version fields in `Sources/PiPTray/Info.plist` and add a matching release note in `Releases/`. Commit on main.
2. Rehearse locally with `./tools/release.sh 1.0.1 --dry-run`, substituting the intended version. The script runs the checks from a clean Git archive and prints the output directory.
3. Inspect the DMG and generated cask. Test setup, Accessibility denial and recovery, each browser separately, both together, playback, resizing, Party Mode and Esc. Verify an upgrade preserves settings.
4. Push the reviewed commit to main. Run `./tools/release.sh 1.0.1` to publish the tested build, SHA-256 file and release notes, then update the tap. The first release requires both repositories to be public.
5. Verify the download and Homebrew installation from a clean account. Confirm the application version and test a native PiP window. Record any limits on the tests performed.

The release directory is `.build/releases/<commit>/`. Keep it until both channels are verified. Repeating the command on the same commit checks existing assets before uploading missing ones. An interrupted release can be resumed from the draft. If the tap update fails, its previous version remains available. A tag or checksum conflict stops publication for manual inspection. Never overwrite an existing version with different bytes.
