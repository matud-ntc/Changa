# Changa

Addon para **World of Warcraft: Forever**. Te muestra qué misiones podés hacer a tu nivel, agrupadas por zona y por mazmorra y ordenadas por cuánta experiencia dan, para que sepas dónde conviene ir a subir.

Se ve como un diario de mazmorras: una tarjeta por zona o mazmorra, y adentro de cada una las misiones con sus recompensas, los jefes con lo que sueltan y el mapa.

## Instalar

Necesita **[Questie](https://www.curseforge.com/wow/addons/questie)** (trae QuestieDB, de donde Changa saca las misiones). Si ya lo tenés, seguí.

1. Bajá **[Changa.zip](https://github.com/matud-ntc/Changa/releases/latest/download/Changa.zip)**. Usá ese link: el botón verde *Code → Download ZIP* y los *Source code* de la página de releases bajan una carpeta con otro nombre (`Changa-main`, `Changa-0.2.0`) que el juego no reconoce.
2. Abrí el zip y arrastrá la carpeta `Changa` que hay adentro a:
   `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`
   Si usás *Extraer todo*, borrá del destino el `\Changa` que Windows agrega al final; si no, queda `AddOns\Changa\Changa` y el juego no lo ve. Tiene que quedar `AddOns\Changa\Changa.toc`.
3. Cerrá y abrí el juego. En la selección de personaje, en **AddOns**, fijate que esté tildado.

Para actualizar, repetí los mismos pasos y reemplazá la carpeta.

## Uso

| Comando | Qué hace |
|---|---|
| `/changa` | abre o cierra la ventana |
| `/changa <texto>` | busca por zona, misión, quien la da o recompensa |
| `/changa 3 4` | cambia el rango: de tu nivel −3 a tu nivel +4 (el de fábrica) |
| `/changa tracker` | vuelve a mostrar el marco de mazmorra si lo cerraste |

- **Tarjetas:** cada una dice cuántas misiones hay, de qué niveles y cuánta experiencia suman. Las zonas llevan un escudo de la Alianza con el porcentaje de misiones que la Alianza también puede hacer ahí: verde es una zona tranquila, rojo una zona con mucha Alianza dando vueltas.
- **Misiones:** quién la da y dónde, qué hay que hacer, quién la recibe, de qué misión viene y qué recompensas tiene. Te marca las que ya tenés y las que están para entregar.
- **Jefes:** en las mazmorras, cada jefe con su loot.
- **Mapa:** un pin por misión donde se toma; clic en el pin va a la misión.
- **Marco de mazmorra:** adentro de una mazmorra aparece un cuadrito con tus misiones de ahí, sus objetivos y los jefes que ya mataron.

Con **[Baqueano](https://github.com/matud-ntc/Baqueano)** instalado, el botón **Seguir** te arma el camino a la misión. Con **Cheap Upgrades**, el botón **Filtrar** deja solo las recompensas y el loot que tu clase puede usar, y todo lo usable muestra cuánto mejora lo que tenés puesto (+verde, −rojo).

La ventana se mueve, se agranda desde la esquina de abajo a la derecha y se cierra con Esc.

## Para desarrollo

- Misiones, NPCs, objetivos, cadenas y zonas: QuestieDB (`LibQuestieDB.Quest/Npc/Object/Item` y su `ZoneDB`, o el de Questie si está cargado).
- Experiencia: la tabla de Questie con la misma reducción por nivel; para las del registro, la del cliente.
- Jefes: QuestieDB no los trae, así que se deducen: criaturas de la mazmorra que sueltan al menos dos piezas de equipo propias.
- Las misiones nuevas de Forever sin zona de mazmorra en la base están a mano en `DUNGEON_QUESTS`.
- Todo valor del cliente pasa por `Public()` (los "valores secretos" del motor 12.x).

`luajit test/simular.lua [nivel]` corre el addon en un WoW simulado. `test/wow.lua` carga QuestieDB entera como el juego y el personaje desde la SavedVariables de Ficha. Desde QuestieDB 1.1 el addon instalado viene "baked" (los datos en el TOC), así que el test lee una copia "source" de la misma versión en `~/dev/QuestieDB-src` (o `QUESTIEDB_SRC`).

Para publicar una versión: subir `## Version:` en `Changa/Changa.toc`, después `git tag vX.Y.Z && git push --tags`. GitHub Actions arma el zip y crea la release.

La idea de los estados (falta / en el registro / lista) viene de [Forever Dungeon Quests](https://github.com/ImSundee/forever-dungeon-quest) (MIT); no se usa código suyo. El diseño imita el de un diario de mazmorras sin tomar nada de otro addon: texturas y fuentes de Blizzard, datos de QuestieDB.

## Licencia

GPL-3.0. Los datos de misiones vienen de QuestieDB (GPL-3.0).
