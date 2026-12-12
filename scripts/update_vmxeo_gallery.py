"""Rebuild the vmxeo public artwork link index. Fetches HTML/JSON metadata, never artwork bytes.

Dependencies: Python 3.10+, requests, beautifulsoup4. Run from any directory.
Optional --gallery-html accepts the creator's *public*, normally rendered Ko-fi gallery
HTML (including additional pages). A login/challenge page is never a metadata source.
"""
import argparse
import concurrent.futures
import json
import re
import unicodedata
from pathlib import Path
from urllib.parse import parse_qs, urljoin, urlsplit

import requests
from bs4 import BeautifulSoup

ARTIST = "vmxeo"
RSI = "https://robertsspaceindustries.com"
GALLERY = "https://ko-fi.com/vmxeo/gallery"
ALBUM = "https://ko-fi.com/album/Star-Citizen-Ship-Cross-Sections-G2G41926A5"
HUB = RSI + "/community-hub/user/" + ARTIST
OUT = Path(__file__).resolve().parents[1] / "app/src/main/assets/data/vmxeo_gallery.json"
# Individual publicly indexed Ko-fi pages with visible work titles that can be
# missing from the separate RSI gallery. Do not infer CDN addresses from post IDs.
KOFI_WORKS = {
    "IV7V61GJZYB": ("Mirai Guardian - Cross Section and Profile", ["Guardian"]),
    "IM4M819R8WK": ("Anvil C8R Pisces - Cross Section and Profile", ["C8R Pisces", "C8R Pisces Rescue"]),
    "II2I517ATCY": ("ORIG 300i - Cross Section and Profile", ["300i"]),
    "IX8X51WV8TJ": ("RSI Aurora MK2 - Cross Section and Profile", ["Aurora Mk II"]),
    "IC0C51FZ7KP": ("Starlancer MAX // Home Port", ["Starlancer MAX"]),
}
# Public image anchors with the artist's alt titles. These are loaded by the
# Gallery preview on the artist's canonical profile, user-ID page and 300i
# post. Their 480-pixel widths were checked against image headers: Ko-fi's
# preview URL is not the downloadable original, even for filenames containing 8k.
KOFI_IMAGES = {
    "Nyx I Planetary Biome & Hub Atlas": "6e024e04-d4b0-47ac-95e8-9783001ef402_nyx1_planetary_biome_overview_8k.png",
    "RSI Galaxy - Cross Section": "adfa86fb-a693-489b-ab0f-a89077173879_rsi_galaxy_cutaway_poster.png",
    "RSI Aurora Mkii - Cross Section": "185b605f-4d76-4814-be2d-d762af054eaa_rsi_aurora_mkii_finalcopy.png",
    "RSI Constellation Phoenix - Cross Section": "640af3ab-5905-4e11-a175-db4d36ffa321_rsi_constellation_phoenix_gsfinal.png",
    "RSI Constellation Taurus - Cross Section": "25607c7f-01b0-4878-83df-3c0c2af74b4b_rsi_constellation_taurusfinal.png",
    "MISC Freelancer MAX - Cross Section": "8f1ee2da-0385-4b59-9ca8-8d0331ac239a_misc_freelancer_maxcutawayfinal.png",
    "RSI Zeus MKII CL - Cross section": "f0bc3745-eb0c-4512-8866-0c1d16a32e30_rsi_zeus_clfinal.png",
    "CRUS Intrepid - Cross section": "6bcd1342-fe86-40d6-8075-6b5eca96c0b4_crusintrepidcutawayfinal.png",
    "RSI Perseus - Exterior": "3e3fa0df-93d3-4ae5-8ebc-7c6692ec316f_rsi_perseusexterior.png",
    "RSI Perseus - Cross Section": "a0d2e662-8a0b-4896-aaf9-65672c7f9682_rsi_perseuscutaway.png",
    "RSI Skylark - Loadout Breakdown": "9fa644b7-fecf-41aa-adfa-d854e3965d69_rsi_skylarkannotatedfinal.png",
    "RSI Constellation Mk5 Centaurus - Cross Section": "5a3c8370-6b57-4150-bc7b-1fd9233be667_rsi_constellation_mk5_centaurusfinal.png",
    "Drake Ironclad Ortho Cutaway - 8k": "db3de984-df73-454e-80c1-70bbc787671e_drak_ironclcutaway8k01final.png",
    "Drake Ironclad Ortho Cutaway": "27040bea-b388-4e4e-9098-9a0204cecf56_drak_ironclorthocutaway02copy.png",
    "GLSN Basher - Profile": "6ea2baee-9f29-408c-8934-2476500fbaf3_glsnbasherrender8kfinal.png",
    "Drake Clipper - Cross Section and Profile": "e7e7fbc2-bd6e-4d2a-b099-3b735cb8c20f_drak_clipper_cutaway_final.png",
}
# The author uses common abbreviations, spellings and variants in titles. Map
# only model names explicitly present, keeping ambiguous model families distinct.
TITLE_MODELS = {
    "constellation taurus": "Constellation Mk IV Taurus",
    "constellation phoenix": "Constellation Mk IV Phoenix",
    "constellation mk5 centaurus": "Constellation Mk V Centaurus",
    "aurora mkii": "Aurora Mk II", "aurora mk2": "Aurora Mk II",
    "saber raven": "Sabre Raven", "syulen": "Syulen", "s 65 stingray": "S-65 Stingray",
    "cx8 pisces": "C8X Pisces Expedition", "starlite": "Starlite", "clipper": "Clipper",
    "zeus mkii cl": "Zeus Mk II CL", "basher": "Basher", "bengal": "Bengal", "cutlass": "Cutlass",
    "spirit d1": "Spirit D1", "600i": "600i", "skylark": "Skylark",
    "reliant sen": "Reliant Sen", "reliant kore": "Reliant Kore", "pulse lx": "Pulse LX",
}
ID_RE = re.compile(r"I[A-Z0-9]{6,24}\Z")
KO_LINK = re.compile(r"(?:https?://)?(?:www\.)?ko-fi\.com/(?:i/|(?:vmxeo|Y8Y2GYVU8)(?:/gallery)?\?viewimage=)(I[A-Za-z0-9]{6,24})",re.I)
SHORT_LINK = re.compile(r"https://t\.co/[A-Za-z0-9]+")
SAFE_CDN = {"robertsspaceindustries.com", "theverse.robertsspaceindustries.com", "media.robertsspaceindustries.com", "storage.ko-fi.com", "cdn.ko-fi.com", "dto9r5vaiz7bu.cloudfront.net", "preview.redd.it"}

# vmxeo's public Reddit gallery_data order and media_metadata URLs. Where
# identified, the key is the matching public Ko-fi work. Otherwise the
# original artist's Reddit post is the source. Signatures are published URLs.
REDDIT_GALLERIES = {
    "kofi-e7e7fbc2-bd6e-4d2a-b099-3b735cb8c20f": {
        "title": "Drake Clipper - Cross Section and Profile",
        "shipNames": ["Clipper"],
        "post": "1up0qew/drake_clipper_cross_section_and_profile",
        "publishedAt": "2026-07-06T15:32:46.000Z",
        "images": [
            ("d8hm5u2vombh1", 7680, 5120, 640, "c0eb1d887471373b16e676ad0ce1c795ddced40b", "5372063ff3a708c62fc782c643cc8b9640ae1aad"),
            ("bhjp0d9xombh1", 7680, 5120, 640, "01707e33c0c09cc4650a22f2ad0a304bf3de4792", "d84969666362d14efd96b109b70b0e8d7bd500d4"),
        ],
    },
    "reddit-1tfqhhk": {
        "title": "Drake Command Module - Cross Section and Profile",
        "shipNames": ["Command Module"],
        "post": "1tfqhhk/drake_command_module_cross_section_and_profile",
        "publishedAt": "2026-05-17T14:04:48.000Z",
        "images": [
            ("3s0xksfifp1h1", 7680, 5120, 640, "5b0b0274dc0a9a18a2e4674246c87755c6adc2d3", "813e4feeb3458462bcc27b3135839e2072c7bc40"),
            ("x333t6tjfp1h1", 7680, 5120, 640, "1bbea9a0b6d561a35090e0a6f18a234207841c44", "0a95d0257fade4b27c2df0975d2a4b333bc0d85f"),
        ],
    },
    "reddit-1svbfcw": {
        "title": "MISC Hull B - Cross Section and Profile",
        "shipNames": ["Hull B"],
        "post": "1svbfcw/misc_hull_b_cross_section_and_profile",
        "publishedAt": "2026-04-25T12:54:13.000Z",
        "images": [
            ("2bdi4t3v2cxg1", 10240, 4320, 640, "f0f50b7ad76e7b8f640406e6991a0370074c58b9", "6953108d5c86adacd4c5ee47bbfc15530139d0a8"),
            ("6f0v7y0x2cxg1", 10240, 4320, 640, "e641b27b09ba1b38901cb45234604b929a818f15", "29aae00047a370953fe21df62301eefd231106ff"),
        ],
    },
    "reddit-1oeysra": {
        "title": "GLSN Shiv - Cross Section and Profile",
        "shipNames": ["Shiv"],
        "post": "1oeysra/glsn_shiv_cross_section_and_profile",
        "publishedAt": "2025-10-24T14:11:13.000Z",
        "images": [
            ("0fmw1drvh2xf1", 10240, 4320, 640, "810c8b18a22d6691a80de917f6b6443ad69f1f4a", "1d6dded300923b04bf0bd779f22c641a44e24c69"),
            ("6f4u1xkwh2xf1", 10240, 4320, 640, "13a19353533aee1786296e5beb382bb849537ac5", "699fdb84143045ac0b054338d9821c95b4ca21f1"),
        ],
    },
    "reddit-1obioqp": {
        "title": "ANVL Paladin - Cross section and Profile",
        "shipNames": ["Paladin"],
        "post": "1obioqp/anvl_paladin_cross_section_and_profile",
        "publishedAt": "2025-10-20T13:14:37.000Z",
        "images": [
            ("adp9vchxn9wf1", 10240, 4320, 640, "87f3c8e906aa6244ac31e6b2d041a9680ecf0845", "dffba083f11157f008336643ac89e7606b94bb47"),
            ("ffpzipfyn9wf1", 10240, 4320, 640, "c349501161b8539f0ecc42319df0c2226691b21e", "bba282ad9f964d91be19e076c8b503c0bfb8fac6"),
        ],
    },
    "IX8X51WV8TJ": {
        "title": "RSI Aurora MK2 - Cross Section and Profile",
        "shipNames": ["Aurora Mk II"],
        "post": "1s6ubbv/rsi_aurora_mk2_cross_section_and_profile",
        "publishedAt": "2026-03-29T12:53:26.000Z",
        "images": [
            ("830updg3ezrg1", 10240, 4320, 640, "c87adaf48acfddac7dd1e625e8c7ab4133cae0f5", "2bd9c51a1406fb3f9afcef6ea53d43b429a8d311"),
            ("01kyxrl4ezrg1", 10240, 4320, 640, "5105617816e91ead3ec8c2b3d616abcc9da8565f", "c415264ced2f0c923ad2da7f61d0bde43953ac6e"),
        ],
    },
    "IV7V61GJZYB": {
        "title": "Mirai Guardian - Cross Section and Profile",
        "shipNames": ["Guardian"],
        "post": "1lcqv91/mirai_guardian_cross_section_and_profile",
        "publishedAt": "2025-06-16T11:56:33.000Z",
        "images": [
            ("c9azk2792a7f1", 10240, 4320, 640, "b99b7658dde7403513d500db2708c740c41c1fd4", "fb6725fa76beee70bfdb5abe6d956772000006d8"),
            ("1rr2va3b2a7f1", 10240, 4320, 640, "49058b9aceedc068bb78115e9a035c5bcdb8c0fd", "ce1da8bfc394e982eb0c124d53ba4dbf7671266d"),
        ],
    },
    "IM4M819R8WK": {
        "title": "Anvil C8R Pisces - Cross Section and Profile",
        "shipNames": ["C8R Pisces","C8R Pisces Rescue"],
        "post": "1ig5rhg/anvil_c8r_pisces_cross_section_and_profile",
        "publishedAt": "2025-02-02T19:46:15.000Z",
        "images": [
            ("jq0hiomv4sge1", 10240, 4320, 640, "1fed329ac9f900baeaa09225b091e16b7fe4e2b7", "bc6fcc063f8a75ab2048bc6eb9b4d3f8468cf091"),
            ("b31tfu6x4sge1", 10240, 4320, 640, "5500fd190f6f0b1ee7119693778736f4fc90beed", "49bf172d48773f8bde289c000ac7c8fb588996e5"),
        ],
    },
    "II2I517ATCY": {
        "title": "ORIG 300i - Cross Section and Profile",
        "shipNames": ["300i"],
        "post": "1hbtlg9/orig_300i_cross_section_and_profile",
        "publishedAt": "2024-12-11T13:35:49.000Z",
        "images": [
            ("t4dnxr5n286e1", 10240, 4320, 640, "636ee508c9fd5a07589a5d4b683ab39c823587f9", "63a09fe266217f9945205b5f9ac71287ef4a4fa4"),
            ("qrkgq01o286e1", 10240, 4320, 640, "4e7007ceab7bcc3f9d745ad5430cd8fc59f358c2", "25fb893d59c5517184fb47c754b54f863308dd3e"),
        ],
    },
    "IA0A817HQ0K": {
        "title": "ORIG 600i Explorer - Cross Section and Profile",
        "shipNames": ["600i Explorer", "600i Exploration Module", "600i"],
        "post": "1heybsw/orig_600i_explorer_cross_section_and_profile",
        "publishedAt": "2024-12-15T18:04:02.000Z",
        "images": [
            ("f4pu8dj2y17e1", 10240, 4320, 640, "c5c81e092f7d2d1ed69b87816219650dd8abc49a", "b4a61f91892a779a2d51be429a92a21f5721e7b3"),
            ("i4ppjwl3y17e1", 10240, 4320, 640, "d38746f3dcb9f6a0d3ce05b2ba5dfac421b6f544", "4ff7d00e325419f20f3482b3dfadaf05afb42af5"),
        ],
    },
}


def add_reddit_galleries(entries):
    for code, album in REDDIT_GALLERIES.items():
        entry = next((row for row in entries if row["id"] == code), None)
        if entry is None:
            entry = {"id": code, "hubUrl": None}
            entries.append(entry)
        media = []
        for ident, width, height, thumb_width, original_sig, preview_sig in album["images"]:
            base = f"https://preview.redd.it/{ident}.jpg"
            media.append({
                "imageUrl": f"{base}?width={width}&format=pjpg&auto=webp&s={original_sig}",
                "thumbnailUrl": f"{base}?width={thumb_width}&crop=smart&auto=webp&s={preview_sig}",
                "width": width, "height": height,
            })
        reddit_url = f"https://www.reddit.com/r/starcitizen/comments/{album['post']}/"
        entry.update(
            title=album["title"], kind=kind(album["title"]), shipNames=album["shipNames"],
            matchBasis="title", sourceUrl=f"https://ko-fi.com/i/{code}" if ID_RE.fullmatch(code) else reddit_url,
            redditUrl=reddit_url,
            publishedAt=album["publishedAt"], mediaSource="Reddit", media=media,
            imageUrl=media[0]["imageUrl"], thumbnailUrl=media[0]["thumbnailUrl"],
        )

def key(s):
    return " ".join(re.findall(r"[a-z0-9]+",unicodedata.normalize("NFKD",s).encode("ascii","ignore").decode().lower()))

def cdn(url):
    u = urlsplit(url or "")
    return url if u.scheme=="https" and u.hostname in SAFE_CDN and not u.username else None

def kind(title):
    t=key(title)
    if any(x in t for x in ("cross section","cutaway", "cut away")): return "crossSection"
    if "loadout" in t: return "loadout"
    if "atlas" in t or "survey" in t: return "atlas"
    return "art"

def ship_names(title, tags, models):
    if tags: return list(dict.fromkeys(s.strip() for s in tags if s.strip())), "artistTags"
    # A caption after // can name another ship (e.g. Origin 600i // The Intrepid).
    t=" "+key(title.split("//",1)[0])+" "
    found=[k for k in models if " "+k+" " in t]
    names=sorted({models[k] for k in found if not any(k!=other and " "+k+" " in " "+other+" " for other in found)})
    return names, "title" if names else "unmatched"

def state(url):
    response=requests.get(url,timeout=(8,25))
    response.raise_for_status()
    tag=BeautifulSoup(response.content,"html.parser").find("script",id="__NEXT_DATA__")
    if tag is None: raise RuntimeError("Public post metadata missing: "+url)
    return json.loads(tag.string)["props"]["pageProps"]["__APOLLO_STATE__"]

def posts():
    found={}
    for page in range(1,151):
        st=state(HUB+"?page="+str(page))
        query=next(k for k in st["ROOT_QUERY"] if k.startswith("posts("))
        args=json.loads(query[6:-1])["query"]
        if args.get("page")!=page or args.get("author")!=ARTIST: raise RuntimeError("Unexpected author/page")
        listing=st["ROOT_QUERY"][query]
        for ref in listing["metaData"]:
            row=st[ref["__ref"]]
            if row.get("status")=="PUBLISHED" and row.get("type")=="image":
                found[row["uid"]]=RSI+"/community-hub/post/"+row["slug"]+"-"+row["uid"]
        if not listing["hasNextPage"]: return list(found.items()),page
    raise RuntimeError("Pagination did not finish")

def ko_id(url):
    if urlsplit(url).hostname not in {"ko-fi.com","www.ko-fi.com"}: return None
    code=(parse_qs(urlsplit(url).query).get("viewimage") or [urlsplit(url).path.removeprefix("/i/")])[0].upper()
    return code if ID_RE.fullmatch(code) else None

def linked_ko_ids(body):
    ids=list(dict.fromkeys(m.group(1).upper() for m in KO_LINK.finditer(body)))
    # A short link is resolved only to its first public HTTP redirect. No
    # cookies, destination request or challenge negotiation is necessary.
    for url in dict.fromkeys(SHORT_LINK.findall(body)):
        try:
            r=requests.head(url,allow_redirects=False,timeout=(4,8))
            code=ko_id(urljoin(url,r.headers.get("Location",""))) if r.is_redirect else None
            if code and code not in ids: ids.append(code)
        except requests.RequestException:
            continue
    return ids

def detail(post):
    uid,url=post
    st=state(url)
    root=next((p for p in st.values() if p.get("__typename")=="Image" and p.get("uid")==uid),{})
    if st.get(root.get("account",{}).get("__ref"),{}).get("nickname")!=ARTIST or root.get("status")!="PUBLISHED":
        raise RuntimeError("Cannot confirm published author: "+url)
    images=[]
    for ref in root.get("media",[]):
        m=st[ref["__ref"]]
        if m.get("type")!="GALLERY": continue
        original=cdn(m.get("fullsize") or m.get("url"))
        thumb=cdn(m.get("thumbnail"))
        if original or thumb: images.append({"imageUrl":original,"thumbnailUrl":thumb})
    return uid,url,root["title"].strip(),root.get("createdAt"),[st[s["__ref"]]["name"] for s in root.get("ships",[])],images,linked_ko_ids(root.get("body") or "")

def kofi_page(html):
    soup=BeautifulSoup(html,"html.parser")
    if 'vmxeo' not in soup.get_text(" ",strip=True).lower(): raise ValueError("Cannot confirm Ko-fi artist.")
    for a in soup.select("a[href]"):
        code=ko_id(urljoin(GALLERY,a["href"]))
        pic=a.find("img",alt=True)
        if not code or not pic or not pic["alt"].strip(): continue
        yield code,pic["alt"].strip(),cdn(pic.get("src"))

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gallery-html",type=Path,action="append",default=[])
    parser.add_argument("--output",type=Path,default=OUT)
    args=parser.parse_args()
    links,pages=posts()
    catalog=requests.get(RSI+"/ship-matrix/index",timeout=18)
    catalog.raise_for_status()
    models={key(s["name"]):s["name"].strip() for s in catalog.json()["data"] if s.get("name")}
    models.update(TITLE_MODELS)
    entries=[]; claimed=set()
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        for uid,url,title,date,tags,images,codes in pool.map(detail,links):
            # Home Port links one Ko-fi post for this scene and another for the
            # prior cutaway; the in-text title identifies the former.
            selected=codes[0] if len(codes)==1 else "IC0C51FZ7KP" if "IC0C51FZ7KP" in codes and "Home Port" in title else None
            if selected: claimed.add(selected)
            names,basis=ship_names(title,tags,models)
            source="https://ko-fi.com/i/"+selected if selected else url
            entries.append({"id":selected or "rsi-"+uid,"title":title,"kind":kind(title),"shipNames":names,"matchBasis":basis,
                "sourceUrl":source,"hubUrl":url,"publishedAt":date,"mediaSource":"RSI Community Hub","media":images,
                "thumbnailUrl":images[0]["thumbnailUrl"] if images else None,"imageUrl":images[0]["imageUrl"] if images else None})
    extras={code:(name,names,None) for code,(name,names) in KOFI_WORKS.items()}
    for path in args.gallery_html:
        for code,title,thumb in kofi_page(path.read_text(encoding="utf-8-sig")):
            extras[code]=(title,ship_names(title,[],models)[0],thumb)
    for code,(title,names,thumb) in extras.items():
        if code in claimed: continue
        # Treat separately published revisions as individual works. Merge only
        # an identical work title or a reviewed equivalence at this exact URL.
        same=next((row for row in entries if key(row["title"])==key(title) and row["sourceUrl"]==row["hubUrl"]),None)
        if same:
            same.update(id=code,sourceUrl="https://ko-fi.com/i/"+code)
            continue
        entries.append({"id":code,"title":title,"kind":kind(title),"shipNames":names,"matchBasis":"title" if names else "unmatched",
            "sourceUrl":"https://ko-fi.com/i/"+code,"hubUrl":None,"publishedAt":None,"mediaSource":"Ko-fi","media":[],
            "thumbnailUrl":thumb,"imageUrl":None})
    for title, path in KOFI_IMAGES.items():
        preview = "https://storage.ko-fi.com/cdn/useruploads/post/" + path
        existing = next((row for row in entries if key(row["title"]) == key(title)), None)
        if existing:
            # Keep the preview separately from the full-sized RSI copy.
            existing["koFiThumbnailUrl"] = preview
            continue
        names, basis = ship_names(title, [], models)
        entries.append({"id":"kofi-" + path.split("_",1)[0], "title":title, "kind":kind(title), "shipNames":names,
                        "matchBasis":basis, "sourceUrl":GALLERY, "hubUrl":None, "publishedAt":None,
                        "mediaSource":"Ko-fi", "koFiThumbnailUrl":preview,
                        "media":[{"imageUrl":None,"thumbnailUrl":preview}], "thumbnailUrl":preview, "imageUrl":None})
    add_reddit_galleries(entries)
    entries.sort(key=lambda row: (row["publishedAt"] or "",row["title"]),reverse=True)
    if not entries or len({r['id'] for r in entries})!=len(entries): raise RuntimeError("Empty or duplicate work index")
    output={"schemaVersion":1,"artist":ARTIST,"galleryUrl":GALLERY,"albumUrl":ALBUM,"hubUrl":HUB,
        "coverage":{"hubPages":pages,"hubImagePosts":len(links),"koFiComplete":False,
                    "redditImagePosts":len(REDDIT_GALLERIES)},"works":entries}
    temp=args.output.with_suffix(".json.tmp")
    temp.write_text(json.dumps(output,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    temp.replace(args.output)
    print(f"{pages} author pages, {len(entries)} works, {sum(len(r['media']) for r in entries)} images")
if __name__=="__main__":
    main()
