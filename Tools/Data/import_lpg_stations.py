"""Import the EMSD public LPG register into the app's offline station catalog.

Pass the English and Traditional Chinese list_LPGFillingStation_1343.js
files loaded by the register, followed by the download date (YYYY-MM-DD).
The open data CSV can lag behind the register on operators and reopenings.
"""
import json
import re
import sys
from datetime import date
from pathlib import Path

SOURCE = "https://www.emsd.gov.hk/tc/gas_safety/lpg_vehicle_scheme/publications/general/location_of_lpg_filling_station/index.html"
DESTINATION = Path(__file__).resolve().parents[2] / "GorillaTranslate/Resources/lpg_stations.json"


def clean(value):
    return re.sub(r"\s+,", ",", " ".join(value.split()))


def read_register(path):
    script = Path(path).read_text(encoding="utf-8-sig").strip()
    prefix = "var records = "
    if not script.startswith(prefix) or not script.endswith(";"):
        raise ValueError(f"Unexpected EMSD register format: {path}")
    # The array uses JS apostrophe escapes, which JSON does not allow.
    rows = json.loads(script[len(prefix):-1].replace(r"\'", "'"))
    by_id = {int(row[1]): row for row in rows}
    if not rows or len(by_id) != len(rows):
        raise ValueError(f"Missing or duplicate station entries: {path}")
    return by_id


def stations(english, chinese):
    if english.keys() != chinese.keys():
        raise ValueError("The two EMSD registers list different station IDs")
    for station_id, row in english.items():
        _, _, operator_en, en, _, site_en, latitude, longitude = row
        _, _, operator_zh, zh, _, site_zh, lat_zh, lon_zh = chinese[station_id]
        lat, lon = float(latitude), float(longitude)
        dedicated = site_en == "Yes"
        if (lat, lon) != (float(lat_zh), float(lon_zh)) or dedicated != (site_zh == "是"):
            raise ValueError(f"Register entries do not match for station {station_id}")
        if not (22.15 <= lat <= 22.60 and 113.80 <= lon <= 114.48):
            raise ValueError(f"Station {station_id} falls outside Hong Kong: {lat}, {lon}")

        operator_en, operator_zh, en, zh = map(clean, (operator_en, operator_zh, en, zh))
        availability = "open"
        for phrase, status in (
            ("under maintenance", "maintenance"),
            ("construction in progress", "construction"),
            ("revalidation in progress", "revalidation"),
            ("for vehicles inside the airport restricted area", "restricted"),
        ):
            if phrase in en.lower():
                availability = status
                en = re.sub(r"\s*[\[(]" + phrase + r"[\])]\s*$", "", en, flags=re.I)
                zh = re.sub(r"\s*[\[(（](?:維修中|覆檢進行中|供機場禁區車輛使用|建造中|興建中)[\])）]\s*$", "", zh)
                break
        if not all((operator_en, operator_zh, en, zh)):
            raise ValueError(f"Missing name or address for station {station_id}")
        yield {
            "id": station_id,
            # The register publishes operators and locations rather than separate station names.
            "nameEnglish": f"{operator_en} LPG Filling Station — {en}",
            "nameTraditionalChinese": f"{operator_zh} {zh}石油氣加氣站",
            "addressEnglish": en,
            "addressTraditionalChinese": zh,
            "latitude": lat, "longitude": lon,
            "dedicated": dedicated,
            "availability": availability,
        }


if __name__ == "__main__":
    english_path, chinese_path, retrieved_on = sys.argv[1:]
    date.fromisoformat(retrieved_on)
    records = list(stations(read_register(english_path), read_register(chinese_path)))
    DESTINATION.write_text(json.dumps({
        "source": SOURCE, "retrievedOn": retrieved_on, "stations": records,
    }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Imported {len(records)} stations, {sum(r['dedicated'] for r in records)} dedicated.")
