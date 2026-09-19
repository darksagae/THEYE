#!/usr/bin/env python3
"""Fetch the photographs the demo seeders put on their catalogue rows.

Run once; the results are committed. Seed time copies from `docs/demo_photos/`
and never touches the network — these products' whole claim is that they work
with no connection, and a seeder that needed one would be a poor advertisement
for that. This script exists so the set can be re-checked or refreshed, not as
a build step.

    scripts/fetch_demo_photos.py                  # only what is missing
    scripts/fetch_demo_photos.py --refresh        # re-fetch everything
    scripts/fetch_demo_photos.py restaurant_manager pharma_pos

## Where the pictures come from, and why it matters

Openverse, filtered to `cc0,pdm` — Creative Commons Zero and public domain
mark. Those two carry **no attribution obligation**, which is the reason for
the filter: these images end up in a contact sheet that gets published, and a
CC-BY photograph there would put the repository in breach the moment the sheet
was shared without a credit line beside each frame.

`docs/demo_photos/CREDITS.json` records where each one came from anyway. CC0
does not require it; being able to answer "where did that picture come from"
a year from now does.

## Deliberately partial

Some catalogue rows are left with no photograph. That is not an oversight and
should not be "fixed": a real shop has pictures for some of its stock and not
the rest, and the screens have to look right in both states. The initials
fallback is then exercised by the screenshots rather than only by the tests.

## People

There are none here on purpose. Four products' catalogues are pupils, members
and staff, and seeding real strangers' faces as this system's records — then
publishing them — is not the same act as putting a photograph of pilau on a
menu. Those keep their initials, which is also what a real school sees on day
one, since most never upload a photograph at all.
"""

import argparse
import json
import os
import subprocess
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'docs', 'demo_photos')
CREDITS = os.path.join(OUT, 'CREDITS.json')

API = 'https://api.openverse.org/v1/images/'
UA = 'THEYE-demo-seed/1.0 (+https://theye.7void.uk)'

# The long edge. Big enough that a picture-led card at 180 logical pixels on a
# 2x screen is not upscaled, small enough that forty of them are megabytes
# rather than tens of them.
LONG_EDGE = 600

# slug -> the words to search for.
#
# The slug is what the seeder looks up, so it has to match the seeded row it
# belongs to; the query is what actually finds a usable picture, which is
# often not the product's own name. "Rolex" finds watches, "Coartem" finds
# nothing at all, and "posho" is a Ugandan word an American photo archive has
# never heard of.
WANTED = {
    'restaurant_manager': [
        ('login', 'restaurant dining room interior', ['restaurant','dining','table']),
        ('pilau-with-beef', 'pilaf rice', ['pilaf','pilau','rice']),
        ('grilled-tilapia', 'grilled tilapia fish', ['tilapia','fish']),
        ('chicken-luwombo', 'chicken stew bowl', ['chicken','stew']),
        ('matoke-groundnut', 'cooked green banana', ['banana','plantain','matoke']),
        ('rolex', 'chapati egg wrap', ['chapati','wrap','omelet','omelette']),
        ('chips-masala', 'french fries plate', ['fries','chips','potato']),
        ('soda', 'soda bottle drink', ['soda','cola','soft drink','bottle']),
        ('bottled-water', 'bottled water', ['water']),
        ('fresh-juice', 'fresh orange juice glass', ['juice']),
        ('coffee', 'cup of coffee', ['coffee']),
    ],
    'pharma_pos': [
        ('login', 'pharmacy shelves medicine', ['pharmacy','medicine','shelf']),
        ('paracetamol', 'white tablets pills', ['tablet','pill']),
        ('ibuprofen', 'ibuprofen tablets', ['ibuprofen','tablet','pill']),
        ('amoxicillin', 'capsules medicine', ['capsule']),
        ('antimalarial', 'malaria medicine tablets', ['malaria','tablet','pill','medicine']),
        ('ors', 'oral rehydration salts sachet', ['rehydration','sachet','salts']),
        ('cough-syrup', 'medicine bottle liquid', ['syrup','medicine bottle','bottle']),
        ('surgical-spirit', 'rubbing alcohol bottle', ['alcohol','antiseptic','spirit']),
        ('gauze', 'gauze bandage roll', ['gauze','bandage']),
        ('gloves', 'latex examination gloves', ['glove']),
        ('thermometer', 'thermometer', ['thermometer']),
        ('syringes', 'medical syringe', ['syringe']),
    ],
    'supermarket_pos': [
        ('login', 'supermarket grocery aisle shelves', ['supermarket','grocery','aisle','shelf']),
        ('rice', 'white rice grains', ['rice']),
        ('posho', 'maize flour', ['flour','maize','meal']),
        ('sugar', 'white sugar', ['sugar']),
        ('cooking-oil', 'cooking oil bottle', ['oil']),
        ('beans', 'dried beans', ['bean']),
        ('bread', 'loaf of bread', ['bread','loaf']),
        ('milk', 'milk bottle', ['milk']),
        ('eggs', 'tray of eggs', ['egg']),
        ('soda', 'soda bottle drink', ['soda','cola','soft drink','bottle']),
        ('bottled-water', 'bottled water', ['water']),
        ('bar-soap', 'bar of soap', ['soap']),
        ('washing-powder', 'laundry detergent powder', ['detergent','washing powder','laundry']),
    ],
    'agri_pos': [
        ('login', 'farm field crops agriculture', ['farm','field','crop']),
        ('maize-seed', 'corn kernels', ['maize','corn']),
        ('bean-seed', 'kidney beans dried', ['bean']),
        ('watering-can', 'watering can', ['watering can','can']),
        # No CC0/PDM photograph exists of a 50kg fertiliser sack (DAP, Urea,
        # NPK all show initials for this reason -- a former 'dap-fertiliser'
        # slug here was a title-filter false positive, "Nature's Fertilizer",
        # an unrelated hiking-trail sign that had "fertilizer" in its title
        # and nothing else to do with the product), a knapsack sprayer, or
        # blue copper-fungicide powder -- searched under a dozen phrasings
        # each, nothing but wrong subjects (salmon, saints, graffiti
        # removal). Those rows keep the initials fallback.
        # These three are pinned (searches turn up nothing worth a title
        # filter): a grocer's sacks of grain and beans, a rack of amber
        # dropper bottles, and three antique apothecary bottles. Generic
        # rather than exact-product photographs, reused across the several
        # catalogue rows that are visually the same kind of thing (any bag
        # of granular fertiliser or feed looks like any other in a photo;
        # the same is true of a bottle of liquid chemical or medicine) --
        # true to what the row *is* without claiming to be that exact SKU.
        ('grain-sacks', 'bag of grain', ['sack','bag','grain']),
        ('medicine-bottles', 'brown glass bottle', ['bottle']),
        ('chemical-bottles', 'brown glass bottle', ['bottle']),
    ],
    'car_sales_system': [
        ('login', 'car dealership showroom lot', ['dealership','showroom','car lot','cars']),
        ('toyota-prado', 'toyota land cruiser prado', ['prado','land cruiser','toyota']),
        ('subaru-forester', 'subaru forester', ['forester','subaru']),
        ('mitsubishi-pajero', 'mitsubishi pajero', ['pajero','mitsubishi']),
        ('toyota-wish', 'toyota minivan', ['toyota','van','minivan']),
        ('honda-fit', 'honda fit hatchback', ['honda','fit','jazz']),
        ('toyota-coaster', 'toyota coaster bus', ['coaster','bus','toyota']),
    ],
    # These eight have no catalogue of their own -- their "stock" is pupils,
    # members, tenants or trades, which is exactly the case this script's
    # module docstring explains never gets a photograph. A single login-panel
    # picture of the place or the desk, not a person, is a different thing.
    'produce_system': [
        ('login', 'fresh vegetables market crates', ['vegetable','produce','market','crate']),
    ],
    'movie_box': [
        ('login', 'cinema theatre seats screen', ['cinema','theatre','theater','screen']),
    ],
    'school_manager': [
        ('login', 'empty primary school classroom', ['classroom','school','desk']),
    ],
    'secondary_manager': [
        ('login', 'secondary school building exterior', ['school','building']),
    ],
    'campus_manager': [
        ('login', 'university campus building', ['university','campus','college']),
    ],
    'property_manager': [
        ('login', 'modern house exterior real estate', ['house','property','home','building']),
    ],
    'membership_manager': [
        ('login', 'gym fitness equipment interior', ['gym','fitness','equipment']),
    ],
    'social_manager': [
        ('login', 'laptop computer desk office', ['laptop','computer','desk','office']),
    ],
    'forex_terminal': [
        ('login', 'stock market candlestick chart', ['chart','candlestick','trading','market','stock']),
    ],
}


# Slugs whose picture was chosen by eye, pinned to the exact image.
#
# The search plus a title filter still puts a wartime tank behind "coffee" —
# a real photograph, genuinely titled "Coffee break", of no coffee whatsoever.
# No filter fixes that, so anything the eye rejects gets pinned here and the
# search is not consulted for it again. Reviewed, reproducible, and the reason
# `--candidates` exists.
PINNED = {
    # First pull for "pharmacy shelves medicine" was a hand-painted museum
    # vase with a running dog on it -- of no pharmacy whatsoever. This is an
    # apothecary's own shelf of labelled bottles; old-fashioned, but it is
    # actually medicine on actually a pharmacy shelf, and no one is in it.
    'pharma_pos/login': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvZnJwaGFybWFjeV9tZWRpY2luZV9ibGVzc195b3UtaW1hZ2Uta3ljZno3ZGcuanBn.jpg',
        'title': 'Pharmacy shelf, medicine bottles', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/6046140/free-photo-image-pharmacy-medicine-bottles',
    },
    # First pull was a Volvo showroom -- another company's trademark on our
    # demo login screen. This is an ordinary car park with no dealership
    # signage at all, just cars.
    'car_sales_system/login': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvcHg3MTM1NDItaW1hZ2Uta3d2eGd5NmIuanBn.jpg',
        'title': 'Vehicles, transportation, automobile photo', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/5401542/free-photo-image-cars-parking-lot-aerial',
    },
    # First pull was a real bingo hall with its own signage plastered over a
    # former cinema's facade -- not a cinema, and somebody else's branding.
    # This is the inside of an actual auditorium: red seats, nobody in them.
    'movie_box/login': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvdXB3azYxODU3MTI4LXdpa2ltZWRpYS1pbWFnZS1rb3dka2RqYy5qcGc.jpg',
        'title': 'Theatre seats, rows', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/8577128/free-photo-image-cinema-theatre-seats',
    },
    # First pull was a close crop of a beach hut's roofline -- nothing like
    # a house. This is an ordinary residential street, no one on it.
    'property_manager/login': {
        'url': 'https://cdn.stocksnap.io/img-thumbs/960w/JDQIGEGDBB.jpg',
        'title': 'Suburban Street', 'licence': 'cc0',
        'source': 'https://stocksnap.io/photo/suburban-street-JDQIGEGDBB',
    },
    # "supermarket grocery aisle shelves" turns up nothing titled for an
    # aisle; this is a supermarket's vegetable section, close enough for a
    # login-panel picture of the place.
    'supermarket_pos/login': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvZmwyMzIyMjM4MDU2NC1pbWFnZS1reWNqcXdzeC5qcGc.jpg',
        'title': 'Vegetables in a supermarket', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/3524223/free-photo-image-supermarket-vegetables-food',
    },
    # "farm field crops agriculture" returns dated agency stills with people
    # working the land; this is an empty field of a real crop, no one in it.
    'agri_pos/login': {
        'url': 'https://live.staticflickr.com/65535/2288311189_fb0cb14fa3.jpg',
        'title': 'Rapeseed and sky, Yellow Mellow', 'licence': 'pdm',
        'source': 'https://www.flickr.com/photos/16210667@N02/2288311189',
    },
    # A market stall's sacks of beans and grain -- stands in for any bagged
    # feed row (layers mash, broiler starter): no CC0 photograph of the
    # specific product exists, but this is genuinely a real photograph of
    # bagged grain, not a stock illustration.
    # Not the same photo as bean-seed.jpg's own sacks (which already used
    # "Large sacks various beans seeds") -- this one for a visibly different
    # row of open sacks, so two unrelated catalogue rows don't show pixel-
    # identical pictures next to each other on the same POS grid.
    'agri_pos/grain-sacks': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvcHgxMTU5MDU3LWltYWdlLWt3dnc4ZTE2LmpwZw.jpg',
        'title': 'Free variety beans, lentils, bags', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/1159057/free-photo-image-beans-lentils-bag',
    },
    # A rack of amber dropper bottles -- stands in for a veterinary medicine
    # row (Newcastle vaccine, Oxytetracycline). First searches for "vaccine"
    # or "medicine vial" return museum art and Getty stills of people being
    # jabbed; this is genuinely bottled medicine, nobody in frame.
    'agri_pos/medicine-bottles': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvcHg2MTE1MzYtaW1hZ2Uta3d2eG56bjIuanBn.jpg',
        'title': 'Free medicine bottles image', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/611536/free-photo-image-medicine-bottle-pharmacy',
    },
    # Three coloured glass bottles -- stands in for a liquid-pesticide row
    # (Rocket 44 EC, Dudu Acelamectin). "Pesticide bottle" and "insecticide"
    # return a WWII mortar shell and NGO field photographs with people in
    # them; this is real glass bottles of liquid, nothing else in frame.
    'agri_pos/chemical-bottles': {
        'url': 'https://cdn.stocksnap.io/img-thumbs/960w/0CPMDNMOIV.jpg',
        'title': 'Clear, green and amber glass bottles', 'licence': 'cc0',
        'source': 'https://stocksnap.io/photo/glass-bottles-0CPMDNMOIV',
    },
    # "vegetable market stall" search proper: this one is exactly that, and
    # nobody is in the frame.
    'produce_system/login': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvdXB3azYxNzk2MjQyLXdpa2ltZWRpYS1pbWFnZS1rb3dib2JtZS5qcGc.jpg',
        'title': 'Colorful fruit vegetables market stall', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/8506742/free-photo-image-fruit-vegetable-market',
    },
    # "empty primary school classroom" finds nothing plain; this is rows of
    # empty tables and chairs set up for exams, which reads as a classroom
    # closely enough and has no one in it.
    'school_manager/login': {
        'url': 'https://images.rawpixel.com/editor_1024/cHJpdmF0ZS9sci9pbWFnZXMvd2Vic2l0ZS8yMDIyLTA1L2ZsNjc2NjU2ODk4NS1pbWFnZS1rd2tmbmVpcS5qcGc.jpg',
        'title': 'Exam hall tables chairs', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/3617879/free-photo-image-classroom-school-desk',
    },
    # A literal title match for once.
    'secondary_manager/login': {
        'url': 'https://live.staticflickr.com/65535/55394969103_e4a2c61d55_b.jpg',
        'title': 'Secondary School Building', 'licence': 'pdm',
        'source': 'https://www.flickr.com/photos/statelibraryofsouthaustralia/55394969103',
    },
    # Search + title filter returns three wartime photographs and a Kermit
    # meme for this; the fifth was the only real cup of coffee in it.
    'restaurant_manager/coffee': {
        'url': 'https://live.staticflickr.com/65535/52556563265_1d8e116d9e_b.jpg',
        'title': 'Coffee', 'licence': 'cc0',
        'source': 'https://www.flickr.com/photos/196222237@N08/52556563265',
    },
    # "grilled tilapia fish" turns up almost nothing on Openverse, and what
    # it does turn up under that title is a USDA plate of fried tofu. This is
    # the one plated, lit, watermark-free grilled fish fillet the broader
    # "grilled fish" search found.
    'restaurant_manager/grilled-tilapia': {
        'url': 'https://live.staticflickr.com/65535/53664020134_3716760900_b.jpg',
        'title': 'Grilled Fish', 'licence': 'pdm',
        'source': 'https://www.flickr.com/photos/42751184@N06/53664020134',
    },
    # No archive has a photograph titled for a Uganda-style beef pilau. This
    # is spiced rice with no beef pieces visible in this particular bowl --
    # close enough to stand in for the dish on a menu tile, and honestly
    # closer to it than initials are.
    'restaurant_manager/pilau-with-beef': {
        'url': 'https://images.rawpixel.com/editor_1024/cHJpdmF0ZS9sci9pbWFnZXMvd2Vic2l0ZS8yMDIzLTAzL2ZsNTE2NjgwNTU3NjEtaW1hZ2UuanBn.jpg',
        'title': 'Savory Rice Pilaf', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/8735076/savory-rice-pilaf',
    },
    # "malaria medicine tablets" turns up wartime propaganda posters and
    # public-health campaign photos, never a plain capsule. This is a
    # generic blue/white capsule -- close enough for a shelf photo, and it
    # is what the box would actually contain.
    'pharma_pos/antimalarial': {
        'url': 'https://images.rawpixel.com/editor_1024/czNmcy1wcml2YXRlL3Jhd3BpeGVsX2ltYWdlcy93ZWJzaXRlX2NvbnRlbnQvbHIvZnJjYXBzdWxlX3doaXRlX2JsdWVfcGlsbC1pbWFnZS1reWJlNWUxZC5qcGc.jpg',
        'title': 'Medicine capsule', 'licence': 'cc0',
        'source': 'https://www.rawpixel.com/image/6040294/medicine-capsule-free-public-domain-cc0-photo',
    },
}


def titled(result, must):
    """Whether the result's own title backs up the query.

    Openverse ranks on more than the title, so a search for "cup of coffee"
    returns a wartime tank photograph and a search for "soda bottle drink"
    returns a vending machine. Both were in the first pull. Requiring one of
    these words in the title is crude, and it throws away some good pictures,
    but the failure it prevents is a contact sheet with a tank labelled
    Coffee — which is worse than a menu row showing initials.
    """
    title = (result.get('title') or '').lower()
    return any(w in title for w in must)


def search(query):
    """Public-domain images for a query, best first."""
    url = API + '?' + urllib.parse.urlencode({
        'q': query,
        'license': 'cc0,pdm',
        'page_size': 20,
        # A photograph, not a diagram or a logo.
        'category': 'photograph',
    })
    req = urllib.request.Request(url, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=45) as r:
        return json.load(r).get('results', [])


def download(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=45) as r:
        return r.read()


def shrink(raw, dest):
    """Downscale to LONG_EDGE and write a JPEG.

    Through ImageMagick rather than a Python imaging library because that is
    what the rest of the repository's tooling already leans on, and because it
    also flattens whatever came back — several public-domain sources serve
    PNGs with alpha, which a JPEG cannot carry and which would otherwise land
    as a black rectangle.
    """
    p = subprocess.run(
        ['convert', '-', '-background', 'white', '-flatten',
         '-resize', f'{LONG_EDGE}x{LONG_EDGE}>', '-strip',
         '-quality', '82', f'jpeg:{dest}'],
        input=raw, capture_output=True)
    return p.returncode == 0 and os.path.getsize(dest) > 2000


def fetch_one(product, slug, query, must, credits):
    dest = os.path.join(OUT, product, slug + '.jpg')
    os.makedirs(os.path.dirname(dest), exist_ok=True)

    pin = PINNED.get(f'{product}/{slug}')
    if pin:
        try:
            if shrink(download(pin['url']), dest):
                credits[f'{product}/{slug}'] = dict(pin, query=query, pinned=True)
                print(f'  {slug:20} pinned {os.path.getsize(dest)//1024:4}KB')
                return True
        except Exception as e:
            print(f'  {slug:20} pinned fetch failed: {e}')
            return False

    try:
        results = search(query)
    except Exception as e:
        print(f'  {slug:20} search failed: {e}')
        return False

    # Walk the results rather than taking the first: an entry can point at a
    # URL that 404s, or at something ImageMagick cannot read, and a missing
    # picture here shows up as initials in a screenshot nobody looks at twice.
    for r in results:
        url = r.get('url')
        if not url or not titled(r, must):
            continue
        try:
            raw = download(url)
        except Exception:
            continue
        if not shrink(raw, dest):
            continue
        credits[f'{product}/{slug}'] = {
            'query': query,
            'title': r.get('title'),
            'licence': r.get('license'),
            'source': r.get('foreign_landing_url') or url,
        }
        print(f'  {slug:20} {r.get("license"):5} {os.path.getsize(dest)//1024:4}KB')
        return True

    print(f'  {slug:20} nothing usable found')
    return False


def candidates(product, slug, query, must, out_dir):
    """Write every passing candidate out, for a human to choose between.

    The point of the whole script is a picture that shows what it says it
    shows, and no amount of filtering gets there on its own. This is the step
    where somebody looks.
    """
    os.makedirs(out_dir, exist_ok=True)
    n = 0
    for r in search(query):
        url = r.get('url')
        if not url or not titled(r, must):
            continue
        dest = os.path.join(out_dir, f'{slug}__{n}.jpg')
        try:
            if not shrink(download(url), dest):
                continue
        except Exception:
            continue
        print(f'{n}  {url}')
        n += 1
        if n >= 8:
            break
    return n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('products', nargs='*', default=None)
    ap.add_argument('--refresh', action='store_true',
                    help='re-fetch even what is already on disk')
    ap.add_argument('--candidates', metavar='SLUG',
                    help='write the choices for one slug to /tmp for review')
    ap.add_argument('--into', default='/tmp/candidates')
    args = ap.parse_args()

    if args.candidates:
        for product, items in WANTED.items():
            for slug, query, must in items:
                if slug == args.candidates and (
                        not args.products or product in args.products):
                    print(f'{product}/{slug}: {query}')
                    candidates(product, slug, query, must, args.into)
                    return 0
        sys.exit(f'no such slug: {args.candidates}')

    wanted = {k: v for k, v in WANTED.items()
              if not args.products or k in args.products}
    if not wanted:
        sys.exit(f'no such product; known: {", ".join(WANTED)}')

    credits = {}
    if os.path.exists(CREDITS):
        credits = json.load(open(CREDITS))

    missing = 0
    for product, items in wanted.items():
        print(product)
        for slug, query, must in items:
            dest = os.path.join(OUT, product, slug + '.jpg')
            if os.path.exists(dest) and not args.refresh:
                print(f'  {slug:20} have it')
                continue
            if not fetch_one(product, slug, query, must, credits):
                missing += 1
            time.sleep(0.4)   # the API is free; do not hammer it

    os.makedirs(OUT, exist_ok=True)
    with open(CREDITS, 'w') as f:
        json.dump(credits, f, indent=2, sort_keys=True)
        f.write('\n')

    print(f'\n{len(credits)} photographs, {missing} could not be found')
    return 1 if missing else 0


if __name__ == '__main__':
    sys.exit(main())
