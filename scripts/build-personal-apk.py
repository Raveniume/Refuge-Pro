"""Build the private, font-inclusive Refuge APK from an owner's local PingFang files."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from local_fonts import digest, prepare_faces

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "app/build"
FONT_PATH = "flutter_assets/personal_fonts"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fonts", type=Path, help="Directory containing the owner's SC and TC TTF files")
    options = parser.parse_args()
    sdk = Path(os.environ.get("ANDROID_HOME", r"D:\Android\Sdk"))
    env = dict(os.environ, ANDROID_HOME=str(sdk), ANDROID_SDK_ROOT=str(sdk))
    if not env.get("JAVA_HOME") and Path(r"D:\Android\jdk-21\bin\javac.exe").is_file():
        env["JAVA_HOME"] = r"D:\Android\jdk-21"
    generated = BUILD / "generated/personalAssets" / FONT_PATH
    generated.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=BUILD) as tmp:
        faces = list(prepare_faces(options.fonts.resolve(strict=True), Path(tmp)))
        expected = {face.name: digest(face) for face in faces}
        for face in faces:
            os.replace(face, generated / face.name)
    gradle = ROOT / ("gradlew.bat" if os.name == "nt" else "gradlew")
    subprocess.run([gradle, "-PpersonalFonts=true", ":app:assemblePersonal"], cwd=ROOT, env=env, check=True)
    apk = BUILD / "outputs/apk/personal/app-personal.apk"
    with ZipFile(apk) as z:
        prefix = f"assets/{FONT_PATH}/"
        contents = {n[len(prefix):]: hashlib.sha256(z.read(n)).hexdigest()
                    for n in z.namelist() if n.startswith(prefix) and not n.endswith("/")}
        if contents != expected:
            raise RuntimeError("Personal APK font manifest does not match the prepared family")
        fleet = BUILD / "generated/personalAssets/ships/fleet"
        if fleet.exists():
            refs = json.loads(z.read("assets/ships/fleet/index.json"))
            models = json.loads((ROOT / "app/src/main/assets/data/holoviews.json").read_bytes())["models"]
            for model in models:
                code = str(model["id"])
                if f"assets/ships/{code}.uvmesh" in z.namelist():
                    for layer in ('paint', 'normals', 'finish'):
                        z.getinfo(f'assets/ships/hercules_{layer}.webp')
                    continue
                if f"assets/ships/{code}.mesh" in z.namelist():
                    continue
                key = hashlib.sha256(model["url"].encode()).hexdigest()[:18]
                if refs.get(code) != key or z.getinfo(f"assets/ships/fleet/{key}.pack").file_size < 8:
                    raise RuntimeError(f"Incomplete offline asset for {code}")
            print(f"Offline geometry: {len(models)} ship entries")
        for abi in ["armeabi-v7a", "arm64-v8a", "x86_64"]:
            for lib in ["libapp.so", "libflutter.so"]:
                if z.getinfo(f"lib/{abi}/{lib}").file_size == 0:
                    raise RuntimeError("Missing AOT payload")
    tools = sdk / "build-tools/36.0.0"
    signer = tools / ("apksigner.bat" if os.name == "nt" else "apksigner")
    subprocess.run([signer, "verify", "--print-certs", apk], env=env, check=True)
    badging = subprocess.check_output([tools / ("aapt.exe" if os.name == "nt" else "aapt"),
                                       "dump", "badging", apk], env=env).decode("utf-8", "replace").splitlines()[0]
    version = dict(row.split("=", 1) for row in (ROOT / "version.properties").read_text().splitlines() if "=" in row)
    if not all(token in badging for token in ["name='com.refuge.next.compose'",
               "versionCode='" + version["versionCode"] + "'", "versionName='" + version["versionName"] + "'"]):
        raise RuntimeError("Unexpected personal APK identity")
    print(f"{badging}\nPrivate APK: {apk}\nSHA-256: {digest(apk)}")


if __name__ == "__main__":
    main()
