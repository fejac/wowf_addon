# Jak přispět do addonů WoWF.cz

Díky, že chceš pomoct! Vítané jsou opravy chyb v addonech, lepší spolupráce s jinými addony (DialogueUI, DaylightUI,
ElvUI…), úpravy rozhraní a výkonu.

Překlady, texty pro dabing ani nahrávky se přes pull request neopravují – nahlas je ve hře (`/wowf` → Nahlásit
chybu) nebo na Discordu.

## Co do pull requestu nepatří

- **Generovaná data**: `WowfCZ/Data/*`, `WowfCZ_Kronika/Data/*` a `WowfCZ_Bestiar/Data/BestiarData.lua`. Při vydání
  je server vytvoří znovu ze schválených překladů, takže změna v nich by se ztratila.
- **Písmo Friz Quadrata** (`*/Fonts/FRIZQT__.ttf`) a **obrázky kapitol Kroniky** (`WowfCZ_Kronika/Art/*.blp`).
  Do repozitáře nepatří kvůli licenci a velikosti, server je přidává až při vydání.
- **`WowfCZ/ReleaseSignature.lua`**: obsahuje veřejný klíč, kterým addon ověřuje oznámení o nových verzích.
  Změnu klíče nepřevezmeme.

## Vyzkoušení ve hře

1. Nainstaluj si běžné vydání z [wowf.cz](https://wowf.cz) – kvůli datům, dabingu a písmu.
2. Upravené soubory zkopíruj přes nainstalovaný addon do `World of Warcraft\…\Interface\AddOns\WowfCZ…`
   a ve hře napiš `/reload`.
3. Nový soubor musí být uvedený i v `.toc`. Nainstalovaný `.toc` ale nepřepisuj celý: vydání s dabingem v něm má
   navíc řádek `VoiceData.lua`, takže do něj jen doplň svůj soubor.

Zpátky na běžnou verzi se vrátíš novou instalací vydání.

## Testy

Chování addonů se testuje v Lua 5.1 přes Python ([lupa](https://pypi.org/project/lupa/)):

```
pip install -r requirements-test.txt
python -m pytest tests -q
```

Opravu chyby nebo nové chování podlož testem v `tests/` (vzor najdeš v okolních souborech). Testy se spustí samy
i u každého pull requestu.

## Pravidla kódu

- Lua 5.1 jako ve hře. Žádné nové globální proměnné, sdílený stav patří do jmenného prostoru addonu (`ns`).
- Addon musí fungovat na všech klientech z `## Interface` v `.toc`.
- Pozor na chráněné funkce hry (taint): nevolej je z kódu addonu a nepřepisuj herní rámy, když to jde obejít.
- Texty pro hráče piš česky, komentáře v kódu také.

## Pull request

- Jeden pull request = jedna věc. V popisu uveď, co se mění a jak jsi to vyzkoušel (klient, verze, ideálně
  snímek obrazovky).
- Pull request se neslučuje tlačítkem Merge: správce ho převezme do hlavního repozitáře (zůstaneš uvedený jako
  spoluautor commitu) a zavře ho s odkazem. Proč to tak je, popisuje [README](README.md#jak-tenhle-repozitář-vzniká).
- Odesláním pull requestu souhlasíš, že tvůj příspěvek se může šířit pod licencí tohoto repozitáře
  ([LICENSE](LICENSE)) jako součást addonů WoWF.cz.
