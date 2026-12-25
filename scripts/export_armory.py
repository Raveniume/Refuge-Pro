"""Prepare the offline armory. Arguments: starbreaker executable, Data.p4k, Wiki weapons.json, work directory."""
from pathlib import Path
import json
import subprocess
import sys

exe, archive, inventory, work = map(Path, sys.argv[1:])
fixed = work / "fixed"
fixed.mkdir(parents=True,exist_ok=True)
entries = json.loads(inventory.read_text("utf8"))
weapon = {item["class_name"].lower(): item for item in entries if item["sub_type"] in ("Medium","Small","Large")}
parents = {name for name,w in weapon.items() if w["is_base_variant"]}
links = {name:max((k for k in parents if name==k or name.startswith(k+"_")), key=len,default=name) for name in weapon}
(work/"index.json").write_text(json.dumps(links,indent=1), "utf8")
def run(*args):
    return subprocess.run([exe,*args,"--p4k",archive],capture_output=True)
for name,field in (("palette","Palette"),("materials","Material.path")):
    result = run("dcb","query","EntityClassDefinition.Components[SGeometryResourceParams].Geometry.Geometry."+field)
    result.check_returncode()
    (work/(name+".log")).write_bytes(result.stdout)
material = {line.split("\t")[0].split(".")[-1].lower() for line in
            (work/"materials.log").read_text("utf8").splitlines() if "\t" in line.strip()}
for key in sorted(set(links.values()) | (set(links) & material)):
    if key.endswith(("_test_inf_ammo","_reference")) or key=="lbco_pistol_energy_cen01":
        continue
    output=fixed/(key+".glb")
    result=run("entity","export",key,output,"--no-interior","--no-lights","--materials","all","--mip","2","--lod","0","--threads","2")
    (fixed/(key+".log")).write_bytes(result.stderr+result.stdout)
    result.check_returncode()
    print(key,flush=True)
logos = Path(__file__).resolve().parents[1]/"app/src/main/assets/armory"
logos.mkdir(exist_ok=True,parents=True)
for code,asset in {"BEHR":"Behring","GMNI":"Gemini","APAR":"ApocalypseArms","KLWE":"KlausWerner","HDGW":"HedebyGunworks","LBCO":"LightningBoltCompany","KSAR":"Kastak","UTFL":"Ultiflex","CRLF":"Curelife","SASU":"SakuraSun"}.items():
    run("dds","decode",f"Data/UI/SharedAssets/ManufacturerLogos/{asset}_256.dds",logos/(code+".png")).check_returncode()
