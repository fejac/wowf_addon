# WoWF.cz – addony

Zdrojový kód addonů [WoWF.cz](https://wowf.cz): české překlady questů a NPC, dabing, Kronika a Bestiář pro
WoW: Forever.

Hotové addony s překlady a dabingem se stahují z [wowf.cz](https://wowf.cz) nebo přes aplikaci WoWF Desktop.
Tady je jen kód. Překlady, nahrávky, obrázky Kroniky a písmo Friz Quadrata sem nepatří, server je přidává až při
vydání. Soubory v `Data/` jsou jen malá ukázková data, aby šel addon načíst.

| Složka | Co to je |
|---|---|
| [`WowfCZ/`](WowfCZ) | WoWF.cz – překlady, dabing a nastavení (`/wowf`) |
| [`WowfCZ_Kronika/`](WowfCZ_Kronika) | Kronika – deník tvého příběhu (`/kronika`) |
| [`WowfCZ_Bestiar/`](WowfCZ_Bestiar) | Bestiář tvorů (`/bestiar`) |
| [`tests/`](tests) | testy chování addonů v Lua 5.1 (Python + [lupa](https://pypi.org/project/lupa/)) |

Pro autory jiných addonů jsou k dispozici [překlady a dabing questů (English)](WowfCZ/QuestAPI.md)
a [události vyprávění pro titulky, panely a koordinaci zvuku](WowfCZ/NarrationAPI.md).

## Jak přispět

Opravy a vylepšení posílej jako pull request – postup je v [CONTRIBUTING.md](CONTRIBUTING.md). Chyby v překladu
nebo dabingu nahlas přímo ve hře (`/wowf` → Nahlásit chybu) nebo na Discordu, ty se opravují na webu, ne tady.

## Jak tenhle repozitář vzniká

Vývoj WoWF.cz probíhá v neveřejném repozitáři spolu se serverem a webem. Kód addonů se odtamtud po každé změně
automaticky zrcadlí sem. Pull requesty se proto neslučují tlačítkem Merge: správce je převezme do hlavního
repozitáře (autor zůstane uvedený jako spoluautor commitu), změna se sem vrátí při další synchronizaci a PR se
zavře s poděkováním. Na GitHubu pak PR ukazuje stav „Closed“, ne „Merged“ – to je v pořádku.

## Licence

Kód addonů je pod licencí MIT, viz [LICENSE](LICENSE). Výjimkou jsou data: soubory ve složkách `Data/` a data,
která do vydání přidává server (překlady questů, NPC, knih, předmětů, kouzel a rozhraní, texty Kroniky
a Bestiáře, dabing). Jsou tu jen kvůli sestavení a testování addonů a dál se smějí šířit jen beze změny jako
součást addonů WoWF.cz. Části převzaté od jiných autorů mají vlastní licence vedle sebe
(`WowfCZ_Kronika/LICENSE-LoreForever.txt`, `WowfCZ_Bestiar/Data/ForeverHunterPets/LICENSE`,
`*/Fonts/LICENSE-Liberation.txt`).
