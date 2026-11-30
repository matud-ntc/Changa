# Changa

Addon para **World of Warcraft: Forever**. Lee QuestieDB y muestra las misiones que podés hacer a tu nivel, por zona y por mazmorra, al estilo de un diario de mazmorras: grilla de tarjetas, y adentro de cada una las misiones, los jefes y el mapa.

| Comando | Qué hace |
|---|---|
| `/changa` | abre o cierra la ventana |
| `/changa <texto>` | busca por zona, misión, quien la da o item de recompensa |
| `/changa 3 4` | rango: de nivel-3 a nivel+4 (el de fábrica) |
| `/changa tracker` | vuelve a mostrar el marco de mazmorra si lo cerraste |

## La ventana

- **Grilla**: una tarjeta por zona y por mazmorra con misiones a tu nivel, ordenadas por XP total. Cada tarjeta: nombre, cantidad de misiones, `LV a-b` de sus misiones, XP y, en las zonas, el escudo de la Alianza con el % de misiones de la zona (de todos los niveles) que la Alianza puede tomar: verde hasta 25 %, amarillo, rojo desde 60 %; el tooltip muestra las cuentas. Las zonas al aire libre llevan de fondo el arte del mapa del cliente; las mazmorras, calavera y fondo oscuro. Arriba: buscador, y a la derecha el rango de nivel en uso.
- **Misiones**: lista a la izquierda por XP con nivel coloreado, "Desde el nivel N", XP, y el estado (`LA TENÉS`, `PARA ENTREGAR`); las encadenadas muestran la anterior debajo. `Seguir` se la pasa a [Baqueano](../Baqueano) (`/pro <id>`) si está cargado. A la derecha, la página: objetivo, quien la da y dónde (si es adentro de la mazmorra lo dice), quien la recibe, de qué misión viene, recompensas a elegir (icono y nombre por calidad, tooltip del item) y la XP; para las del registro también el dinero. El icono de mapa pone un waypoint donde se toma y abre el mapa del mundo; si el cliente no tiene waypoints, arma la ruta con Shortest Path, y si no, Baqueano.
- **Jefes** (mazmorras): QuestieDB no trae jefes, se derivan: criaturas de la mazmorra que sueltan al menos dos piezas de equipo propias (items que sueltan tres criaturas o menos). Ordenados por nivel; al elegir uno, su loot (propio primero, drops compartidos después) con slot y tipo cuando el cliente los conoce. El retrato es una calavera, salvo que el jefe sea tu objetivo.
- **Filtrar / Quitar filtro** (con Cheap Upgrades): botón en el encabezado; deja solo lo que tu clase puede usar (clase, armadura, arma y profesión si la pide), en el loot y en las recompensas. En todo lo usable, con o sin filtro, el % de Cheap Upgrades contra lo que tenés puesto: +verde, −rojo. Sale de `CheapUpgrades:WatchedInfo`, el mismo veredicto del tooltip.
- **Mapa** (zonas con arte en el cliente): el mapa con un pin por misión donde está quien la da; clic en el pin va a la misión.

## Marco de mazmorra

Adentro de una instancia que es una sección de Changa aparece un marco chico y movible con las misiones de esa mazmorra que tenés en el registro, sus objetivos (los hechos en gris) y los jefes con un tilde cuando mueren (por `ENCOUNTER_END`, `BOSS_KILL` o al verlos muertos como objetivo). Clic en el título abre la mazmorra en la ventana. La posición queda en `ChangaDB.tracker`.

## Datos

- Misiones, quien las da y recibe, objetivos, cadenas y zonas: QuestieDB (`LibQuestieDB.Quest/Npc/Object/Item`), con las mazmorras y mapas de su `ZoneDB` (o el de Questie si está cargado).
- XP: la tabla de Questie con la misma reducción por nivel. Para las del registro, la del cliente.
- Recompensas: items cuyo `questRewards` incluye la misión. Loot de jefes: items de clase arma o armadura por `npcDrops`. El índice de items se arma una sola vez, por partes, al terminar la primera lista.
- Las misiones nuevas de Forever sin zona de mazmorra en la base están a mano en `DUNGEON_QUESTS` (misma lista que Ficha).
- Todo valor del cliente pasa por `Public()` (secret values de 12.x).

La ventana se mueve y se agranda desde la esquina inferior derecha; tamaño y posición quedan en `ChangaDB.frame`. Esc la cierra.

## Probar afuera del juego

```
cd ~/dev/Changa && luajit test/simular.lua [nivel]
```

`test/wow.lua` carga QuestieDB entera como el juego (las entradas Forever de su TOC) y el personaje desde la SavedVariables de Ficha; simula items que llegan async, instancias, objetivos y jefes muertos. `test/simular.lua` recorre la grilla, una zona y una mazmorra con sus pestañas, la búsqueda, el tracker, entregar una misión, subir de nivel y cambiar el rango. No dibuja: anchors y texturas se revisan en el juego.

La idea de los estados (falta / en el registro / lista) viene de [Forever Dungeon Quests](https://github.com/ImSundee/forever-dungeon-quest) (MIT); no se usa código suyo. El layout imita al de DungeonJournal sin tomar nada de él: texturas y fuentes de Blizzard, datos de QuestieDB.
