"""Build the exact Git revision, then publish the same bytes via GitHub and Homebrew."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import time

REPO = "vladvisinescu/fox-pip-tray"
TAP = "vladvisinescu/homebrew-tap"
CASK = "Casks/fox-pip-tray.rb"
ROOT = Path.cwd()


def run(*args, cwd=ROOT, stdin=None):
    return subprocess.run(args, cwd=cwd, input=stdin, text=True, check=True,
                          stdout=subprocess.PIPE).stdout.strip()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def api(endpoint, optional=False, payload=None):
    args = ["gh", "api", endpoint]
    if payload is not None:
        args += ["--method", "PUT", "--input", "-"]
    result = subprocess.run(args, capture_output=True, text=True,
                            input=json.dumps(payload) if payload is not None else None)
    if optional and result.returncode and "HTTP 404" in result.stderr:
        return None
    require(result.returncode == 0, result.stderr or "GitHub API request failed")
    return json.loads(result.stdout)


def make_cask(version, digest):
    return f'''cask "fox-pip-tray" do
  version "{version}"
  sha256 "{digest}"

  url "https://github.com/{REPO}/releases/download/v#{{version}}/Fox-PiP-Tray-#{{version}}-arm64.dmg"
  name "Fox PiP Tray"
  desc "Arrange and control Firefox and Waterfox Picture-in-Picture windows"
  homepage "https://github.com/{REPO}"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Fox PiP Tray.app"

  caveats <<~EOS
    This build is ad hoc signed and has not been notarized by Apple.
    Review the first-launch guide and permissions before opening the app:
      https://github.com/{REPO}#first-launch
  EOS
end
'''


def package(version, commit, stage, tmp):
    checkout = tmp / "source"
    checkout.mkdir()
    with (tmp / "tree.tar").open("wb") as stream:
        subprocess.run(["git", "archive", commit], check=True, stdout=stream)
    run("tar", "-xf", tmp / "tree.tar", "-C", checkout)
    print(run("./tools/test.sh", cwd=checkout))
    name = f"Fox-PiP-Tray-{version}-arm64.dmg"
    dmg = stage / name
    checksum = stage / (name + ".sha256")
    if dmg.exists() or checksum.exists():
        require(dmg.is_file() and checksum.is_file() and
                checksum.read_text() == f"{sha(dmg)}  {name}\n",
                "Incomplete or modified local release. Inspect the cache before retrying.")
    else:
        run("./tools/build.sh", cwd=checkout)
        app = checkout / ".build/Fox PiP Tray.app"
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        require(info["CFBundleShortVersionString"] == version and
                info["LSMinimumSystemVersion"] == "14.0" and "TrayValidationLog" not in info,
                "Invalid release app metadata")
        exe = app / "Contents/MacOS" / info["CFBundleExecutable"]
        require(run("lipo", "-archs", exe) == "arm64", "Expected an arm64 app")
        run("codesign", "--verify", "--strict", "--deep", app)
        folder = tmp / "volume"
        folder.mkdir()
        run("ditto", app, folder / app.name)
        (folder / "Applications").symlink_to("/Applications")
        run("hdiutil", "create", "-volname", "Fox PiP Tray", "-fs", "HFS+",
            "-srcfolder", folder, "-format", "UDZO", tmp / name)
        run("hdiutil", "verify", tmp / name)
        (tmp / name).rename(dmg)
        checksum.write_text(f"{sha(dmg)}  {name}\n")
    cask = stage / "fox-pip-tray.rb"
    cask.write_text(make_cask(version, sha(dmg)))
    run("ruby", "-c", cask)
    print(checksum.read_text().strip(), stage, sep="\n")
    return dmg, checksum, cask


def publish(version, commit, dmg, checksum, cask, notes, tmp):
    tag = "v" + version
    for repo in [REPO, TAP]:
        data = api("repos/" + repo)
        require(data["full_name"] == repo and not data["private"] and data["permissions"]["push"],
                f"Expected a public repository with push access at {repo}")
    require(api(f"repos/{REPO}/commits/main")["sha"] == commit, "Push this revision to main first.")
    ref = api(f"repos/{REPO}/git/ref/tags/{tag}", optional=True)
    if ref:
        require(api(f"repos/{REPO}/commits/{tag}")["sha"] == commit,
                f"{tag} already points to a different commit")
    endpoint = f"repos/{TAP}/contents/{CASK}"
    old = api(endpoint, optional=True)
    if old:
        current = base64.b64decode(old["content"]).decode()
        match = re.search(r'^\s*version "(\d+\.\d+\.\d+)"', current, re.MULTILINE)
        require(match, "Cannot identify current cask version")
        previous = match.group(1)
        require(tuple(map(int, previous.split("."))) <= tuple(map(int, version.split("."))),
                "Refusing to downgrade the tap")
        if previous == version:
            require(current == cask.read_text(), "Conflicting cask for this version")

    def release_info():
        pages = json.loads(run("gh", "api", "--paginate", "--slurp",
                               f"repos/{REPO}/releases?per_page=100"))
        matches = [r for page in pages for r in page if r["tag_name"] == tag]
        require(len(matches) <= 1, "Multiple releases for this tag. Review on GitHub.")
        return matches[0] if matches else None

    release = release_info()
    if not release:
        print(run("gh", "release", "create", tag, "-R", REPO, "--draft", "--target", commit,
                  "--title", f"Fox PiP Tray {version}", "--notes-file", notes))
        # A newly created draft can take a few seconds to appear in the list.
        # Retry only the read so we never create a second draft.
        for delay in (0, 1, 2, 4, 8):
            time.sleep(delay)
            release = release_info()
            if release:
                break
    require(release and (ref or release["target_commitish"] == commit),
            "Cannot verify the release target")
    require(not release["prerelease"], "Refusing to publish a prerelease as stable")
    assets = {asset["name"]: asset for asset in release["assets"]}
    for file in [dmg, checksum]:
        if file.name in assets:
            existing = tmp / file.name
            run("gh", "release", "download", tag, "-R", REPO, "--pattern", file.name,
                "--dir", tmp)
            require(sha(existing) == sha(file), f"Conflicting uploaded file: {file.name}")
        else:
            require(release["draft"], f"Published release is missing {file.name}")
            run("gh", "release", "upload", tag, "-R", REPO, file)
    if release["draft"]:
        print(run("gh", "release", "edit", tag, "-R", REPO, "--draft=false"))
    require(api(f"repos/{REPO}/commits/{tag}")["sha"] == commit, "Published tag mismatch")
    for file in [dmg, checksum]:
        url = f"https://github.com/{REPO}/releases/download/{tag}/{file.name}"
        downloaded = tmp / ("public-" + file.name)
        run("curl", "--fail", "--location", "--silent", "--show-error", "--retry", "3",
            "--output", downloaded, url)
        require(sha(downloaded) == sha(file), "Public asset verification failed")
    if not old or current != cask.read_text():
        payload = {"message": f"Update Fox PiP Tray to {version}",
                   "content": base64.b64encode(cask.read_bytes()).decode()}
        if old:
            payload["sha"] = old["sha"]
        api(endpoint, payload=payload)
    require(base64.b64decode(api(endpoint)["content"]) == cask.read_bytes(),
            "Homebrew cask verification failed")
    print(f"Published https://github.com/{REPO}/releases/tag/{tag}")
    print("Verify installation on a clean Mac with brew install --cask vladvisinescu/tap/fox-pip-tray")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("--dry-run", action="store_true", help="Build and check locally without publishing")
    args = parser.parse_args()
    version = args.version
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "Use a version such as 1.0.1")
    require(not run("git", "status", "--porcelain"), "Commit the release from a clean working tree")
    info = plistlib.loads(Path("Sources/PiPTray/Info.plist").read_bytes())
    require(info["CFBundleShortVersionString"] == version, "Update Info.plist before releasing")
    notes = Path("Releases") / (version + ".md")
    require(notes.is_file(), f"Missing {notes}")
    commit = run("git", "rev-parse", "HEAD")
    stage = ROOT / ".build/releases" / commit
    stage.mkdir(parents=True, exist_ok=True)
    if not args.dry_run:
        require(shutil.which("gh"), "Install GitHub CLI and sign in first")
        run("gh", "auth", "status", "--hostname", "github.com")
    with tempfile.TemporaryDirectory(dir=stage) as directory:
        tmp = Path(directory)
        files = package(version, commit, stage, tmp)
        if not args.dry_run:
            publish(version, commit, *files, notes, tmp)


if __name__ == "__main__":
    main()
