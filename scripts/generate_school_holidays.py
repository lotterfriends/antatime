#!/usr/bin/env python3
"""Erzeugt lib/school_holidays_data.dart: die Schulferien aller Bundesländer.

Schulferien lassen sich nicht berechnen – die Länder legen sie Jahr für Jahr
fest. Die App liefert sie deshalb als Tabelle mit (ohne Verbindung zu einem
Dienst); dieses Skript holt sie beim Entwickeln von der OpenHolidays API
(https://www.openholidaysapi.org) und schreibt die Tabelle neu.

Aufruf aus dem Projektverzeichnis, wenn neue Schuljahre veröffentlicht sind:
    python3 scripts/generate_school_holidays.py
Danach `flutter test` (test/school_holidays_test.dart prüft die Tabelle).

Haben sich die Ferien nicht geändert, bleibt die Datei unberührt (samt
Abrufdatum) – so erzeugt der monatliche Lauf auf GitHub
(.github/workflows/school-holidays.yml) nur dann einen Pull Request, wenn es
etwas Neues gibt.
"""

import datetime
import json
import os
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'lib', 'school_holidays_data.dart')
API = ('https://openholidaysapi.org/SchoolHolidays?countryIsoCode=DE'
       '&languageIsoCode=DE&validFrom={}-01-01&validTo={}-12-31')

# Wie FederalState in lib/holidays.dart.
STATES = ['bw', 'by', 'be', 'bb', 'hb', 'hh', 'he', 'mv', 'ni', 'nw', 'rp',
          'sl', 'sn', 'st', 'sh', 'th']
FIRST_YEAR = 2024
# Die API liefert höchstens drei Jahre je Abfrage.
STEP = 3


def fetch(year_from, year_to):
    request = urllib.request.Request(
        API.format(year_from, year_to), headers={'accept': 'application/json'})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def main():
    this_year = datetime.date.today().year
    entries = {s: set() for s in STATES}
    for year in range(FIRST_YEAR, this_year + 8, STEP):
        for item in fetch(year, year + STEP - 1):
            if item.get('type') != 'School':
                continue
            name = next((n['text'] for n in item['name']
                         if n['language'] == 'DE'), item['name'][0]['text'])
            start = int(item['startDate'].replace('-', ''))
            end = int(item['endDate'].replace('-', ''))
            for sub in item.get('subdivisions', []):
                # Nur ganze Länder (DE-NI), keine Teilgebiete (DE-BY-…).
                parts = sub['code'].split('-')
                if len(parts) == 2 and parts[1].lower() in entries:
                    entries[parts[1].lower()].add((start, end, name.strip()))

    missing = [s for s in STATES if not entries[s]]
    if missing:
        raise SystemExit(f'Keine Ferien für: {", ".join(missing)}')

    last = max(e[1] for rows in entries.values() for e in rows)
    lines = [
        '// Erzeugt von scripts/generate_school_holidays.py – nicht von Hand ändern.',
        '//',
        '// Quelle: OpenHolidays API (https://www.openholidaysapi.org),',
        f'// abgerufen am {datetime.date.today().isoformat()}.',
        '',
        '/// Schulferien je Bundesland (Schlüssel wie `FederalState.name`):',
        '/// erster Tag, letzter Tag (jeweils als Zahl JJJJMMTT) und Name.',
        f'/// Reicht bis {last // 10000}.',
        'const schoolHolidayData = <String, List<(int, int, String)>>{',
    ]
    for state in STATES:
        lines.append(f"  '{state}': [")
        for start, end, name in sorted(entries[state]):
            escaped = name.replace('\\', '\\\\').replace("'", "\\'")
            lines.append(f"    ({start}, {end}, '{escaped}'),")
        lines.append('  ],')
    lines.append('};')
    total = sum(len(rows) for rows in entries.values())
    if os.path.exists(OUT):
        with open(OUT, encoding='utf-8') as f:
            old = f.read().splitlines()
        # Zeile 4 trägt das Abrufdatum: allein dafür nicht neu schreiben.
        if old[:3] + old[4:] == lines[:3] + lines[4:]:
            print(f'{OUT}: unverändert ({total} Einträge, bis {last})')
            return
    with open(OUT, 'w', encoding='utf-8') as f:
        f.write('\n'.join(lines) + '\n')
    print(f'{OUT}: {total} Einträge, bis {last}')


if __name__ == '__main__':
    main()
