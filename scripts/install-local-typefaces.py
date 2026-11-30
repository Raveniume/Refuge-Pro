"""Install the owner's PingFang files for Refuge on the shared Android device."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from fontTools.ttLib import TTFont


FACES = {
    "PingFang Regular.ttf": ("SC", 400),
    "PingFang Medium.ttf": ("SC", 500),
    "PingFang Bold.ttf": ("SC", 600),
    "PingFang Heavy.ttf": ("SC", 700),
    "PingFangTC.ttf": ("TC", 400),
    "PingFangTC-Medium.ttf": ("TC", 500),
    "PingFangTC-Semibold.ttf": ("TC", 600),
}
PROVIDER = "content://com.refuge.next.compose.local-typefaces"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--serial", default="emulator-5554")
    args = parser.parse_args()
    sdk = Path(os.environ.get("ANDROID_HOME", r"D:\Android\Sdk"))

    def adb(*parts, check=True):
        return subprocess.run([sdk / "platform-tools/adb.exe", "-s", args.serial, *parts],
                              check=check, capture_output=True, text=True)

    if args.serial.startswith("emulator-"):
        avd = adb("emu", "avd", "name").stdout.splitlines()[0]
        if avd.strip() != "Shared_Pixel7_API35":
            parser.error("Select the shared AVD or specify a physical device.")
    if not adb("shell", "pm", "path", "com.refuge.next.compose").stdout.strip():
        parser.error("Install Refuge before adding its local fonts.")
    with TemporaryDirectory() as temp:
        staging = Path(temp)
        manifest = []
        for name, (region, weight) in FACES.items():
            matches = list(args.directory.rglob(name))
            if len(matches) != 1:
                parser.error(f"Expected one {name}, found {len(matches)}")
            dest = staging / f"{region}-{weight}.ttf"
            with TTFont(matches[0], recalcTimestamp=False) as font:
                if "PingFang" not in str(font["name"].getDebugName(6)).replace(" ", ""):
                    parser.error(f"Unexpected font in {name}")
                if font.getBestCmap().get(0x24) is None:
                    parser.error(f"Missing dollar glyph in {name}")
                os2 = font["OS/2"]
                os2.usWeightClass = weight
                os2.fsSelection = (os2.fsSelection & ~0x60) | (0x20 if weight >= 700 else 0x40 if weight == 400 else 0)
                font["head"].macStyle = (font["head"].macStyle & ~1) | int(weight >= 700)
                font.save(dest)
            manifest.append(f"{digest(dest)}  {dest.name}")
        content = "\n".join(manifest) + "\n"
        pack = hashlib.sha256(content.encode()).hexdigest()[:16]
        (staging / "SHA256SUMS").write_bytes(content.encode())
        # Files created by ADB on emulated storage can be invisible to the app.
        # Stream through the signature-permission/UID-gated provider instead.
        for font_file in sorted(staging.iterdir()):
            # Windows adb can truncate binary stdin at a DOS EOF byte. Push
            # as binary and redirect on the device, where the shell owns it.
            remote = f"/data/local/tmp/refuge-typeface-{pack}-{font_file.name}"
            try:
                adb("push", str(font_file), remote)
                result = adb("shell", f"content write --uri {PROVIDER}/{pack}/{font_file.name} < {remote}")
                if "Error" in result.stderr + result.stdout:
                    raise RuntimeError("Local font provider refused the write: " + result.stderr)
            finally:
                adb("shell", "rm", "-f", remote, check=False)
        result = adb("shell", "content", "call", "--uri", PROVIDER, "--method", "activate", "--arg", pack)
        if f"active={pack}" not in result.stdout:
            raise RuntimeError("Device font verification did not complete: " + result.stdout + result.stderr)
        print(f"Verified {len(manifest)} faces. Active font pack {pack} on {args.serial}.")


if __name__ == "__main__":
    main()
