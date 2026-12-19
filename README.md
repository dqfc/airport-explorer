# Airport Explorer (Godot 4.8)

Walk around real international airports, explore the country around them, book a
flight and ride it in the cabin to another airport. Time in flight can be sped up.

Open the folder in Godot 4.8 (or later) and press Play. `run/main_scene` is the world map.

## Where the world comes from

Google Earth can't be used here: its 3D data needs a paid API key, and Google's terms
forbid downloading it or using it offline in another engine. The game uses open data
instead, baked into `data/` by `tools/fetch_data.py`:

| What | Source | Licence |
|---|---|---|
| Runways, taxiways, aprons, terminals, gates, stands, jet bridges, buildings (with heights where mapped), roads, railways, rivers, lakes, land use, place names, landmarks | OpenStreetMap via the Overpass API | ODbL (credit "© OpenStreetMap contributors") |
| Ground and sea-floor elevation | AWS Terrain Tiles (Mapzen: SRTM, GMTED, ETOPO1) | Open data |
| World coastline (menu map and land/sea seen from the aircraft) | Natural Earth 1:110m | Public domain |
| Satellite imagery of the ground (10 m, out to 40 km) | Sentinel-2 cloudless 2017, gaps from 2016, by EOX IT Services GmbH ([s2maps.eu](https://s2maps.eu)), contains modified Copernicus Sentinel data 2016 & 2017 | CC BY 4.0 |
| Surface textures (asphalt, roads, concrete, grass, forest floor, rock, roof tiles, paving, terrazzo, carpet, seat fabric, facades, bricks, metal, wood, leather…) | [ambientCG](https://ambientcg.com) | CC0 (public domain) |
| 3D props (potted plants, sofas, armchairs, bistro tables, coffee carts, cash registers, suitcases, wheelchairs, bins, street lamps, benches, planters, shrubs, air-con units, crates, barrels, fire extinguishers, security cameras…), trees (rendered into billboards) and HDR skies | [Poly Haven](https://polyhaven.com) | CC0 (public domain) |
| Animated people, cars and taxis, traffic cones, hydrants, bins, luggage (low-poly, mostly by Quaternius and Kay Lousberg) | [Poly Pizza](https://poly.pizza), listed in `assets/pp/CREDITS.md` | CC0 (public domain) |
| Car parks (surface parking areas) | OpenStreetMap `amenity=parking` | ODbL |

The list of textures and their asset IDs is in `textures/CREDITS.md`, the Poly Haven
models and skies in `assets/CREDITS.md`. To re-download everything:

```
python3 tools/fetch_textures.py     # ambientCG textures
python3 tools/fetch_assets.py       # Poly Haven models, trees and skies
python3 tools/fetch_polypizza.py    # Poly Pizza people, cars and street furniture (CC0 only)
python3 tools/fetch_parking.py      # adds OpenStreetMap car parks to data/airports/*.json
python3 tools/fetch_imagery.py      # satellite imagery + outer terrain (needs Pillow)
godot --path . -s tools/bake_trees.gd && python3 tools/split_trees.py   # tree billboards (needs a GPU)
```

The ground is the satellite image, with OpenStreetMap land use blended in lightly (10 m
satellite pixels can't show narrow grass strips or gardens) and detail textures that add
grass, forest floor, sand, gravel and rock up close. A low-detail ring of real terrain and
imagery reaches 40 km so the horizon is the real landscape. Trees stand where the
satellite image shows woodland and where OpenStreetMap maps parks and forests, with
species chosen for the climate (conifers and broadleaves, quiver trees in the desert,
tropical trees on the islands). Lakes and the sea have reflective water.

Airports: New York JFK, London Heathrow, Paris CDG, Dubai, Singapore Changi, Tokyo Haneda,
Sydney, Los Angeles, Tarawa (TRW, Kiribati) and Nauru (INU). TRW and INU are small island
airfields with one flight a day to airports within about 7,000 km, using narrow-body jets.
OpenStreetMap has no gates mapped there, so a small terminal and gates are generated.

Where OpenStreetMap has no control tower, windsock or fire station, the game generates
one in a clear spot on the airfield. Apron floodlights, approach lights, ground service
vehicles, fuel farms, and the terminal security lanes, baggage reclaim, food courts,
lounges and toilets are also generated.

Each airport covers a 16 × 16 km square of real terrain. The airfield is flattened to its
median elevation. Airlines, liveries and the timetable are made up. Flight times come
from the real great-circle distance.

Refresh or add airports:

```
python3 tools/fetch_data.py            # fetch any airport that has no data yet
python3 tools/fetch_data.py EGLL KJFK  # re-fetch specific ones
```

To add an airport, add an entry to `data/airports.json` (ICAO, coordinates, UTC offset,
blurb) and run the script. It only needs the Python standard library.

## Controls

**At the airport:** WASD + mouse to walk, Shift to run, Space to jump, E to interact
(departures boards, check-in, info desk, shops, food court, lounge, security,
baggage reclaim, toilets, gates). Shops are walk-in stores: press E at a shelf to browse
what it sells, with prices in the local currency, and click an item to buy it. Your
purchases are listed in the airport info (I)., Tab to open departures and book,
F to get in or out of the taxi, G to call the taxi, N for the free-flying sightseeing
camera, T to wait 10 minutes, I for airport and country info, M to zoom the minimap,
H for help, Esc to pause or return to the world map.

**On the plane:** the mouse looks around from your window seat. E stands up or sits down
(you can walk the aisles). C switches between the cabin and the outside view. M shows the
route map. `]`/`[` or 1–7 set time speed (×1 up to ×4000). Enter skips to the next flight
phase. When you land, E leaves the aircraft at the destination gate.

**In-flight service:** the cabin crew bring drinks after take-off, a meal on flights with
more than about 1½ hours of cruise (with a local dish from the departure and destination
countries), extra drinks on long flights, and a snack or breakfast before descent. When
the trolley reaches your row while you're seated, time drops to ×1 and you choose from the
menu. Your food and drink appear on the tray table and are cleared later. Press B to call
a flight attendant during cruise. V switches the seat-back screen between the moving map,
flight information and off.

## Code layout

- `scripts/game.gd`: autoload; airport catalogue, game clock, ticket, input map
- `scripts/airport_builder.gd`: turns the JSON data into terrain, airfield, terminals with interiors, gates, parked aircraft, buildings, roads and trees
- `scripts/airport.gd`, `airport_hud.gd`: airport scene, interactions and HUD
- `scripts/flight.gd`, `cabin.gd`: flight scene; the aircraft stays still and the world moves around it
- `scripts/inflight_service.gd`: cabin crew, trolley, service menus, tray table and seat-back screen
- `scripts/mats.gd`, `shaders/`: textured materials (PBR textures, building facades, terrain detail, water, sky)
- `scripts/props.gd`: places Poly Haven / Poly Pizza models with MultiMeshes; `hdr_sky.gd`: the HDR sky
- `scripts/people.gd`, `crowd.gd`: animated people. The builder lays out thousands of spots (check-in queues,
  gate seats, shops, food court, security, baggage reclaim, forecourts, ground crew); only those within
  about 55 m of the camera get a real model, and walkers wander their terminal avoiding desks and shops
- `scripts/airport_life.gd`: parked cars in the real car parks, terminal forecourts, taxi ranks, generated car parks
- `scripts/road_traffic.gd`: cars driving along the real roads near you, on the correct side for the country
- `scripts/traffic.gd`: aircraft landing and taking off
- `scripts/shop_catalog.gd`: what each shop sells, and prices per currency
- `tools/fetch_imagery.py`, `fetch_assets.py`, `fetch_textures.py`, `bake_trees.gd`, `split_trees.py`: asset downloaders and the tree billboard baker
- `scripts/schedule.gd`: timetable and flight profile (taxi, take-off, climb, cruise, descent, landing)
- `scripts/aircraft_model.gd`: procedural airliners. `terrain.gd`, `mesh_buf.gd`, `geo.gd`: helpers
- `tools/smoke_test.gd`: headless test (`godot --headless --path . -s tools/smoke_test.gd -- EGLL`)
- `tools/service_test.gd`: headless test of the in-flight service
- `tools/shot_test.gd`, `shot_test2.gd`: render screenshots (`godot --path . -s tools/shot_test.gd -- EGLL /some/dir`)
