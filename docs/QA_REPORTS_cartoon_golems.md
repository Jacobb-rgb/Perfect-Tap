# QA report: cartoon 3D golems (2026-11-29/30)

Kept in its own file at the 2026-12-06 landing: docs/QA_REPORTS.md had uncommitted Golem Workers edits in the main checkout. Fold this section into docs/QA_REPORTS.md (after "Golem Workers, phase 2") with the next commit that touches it.

## Cartoon 3D golems (owner 2026-11-29 "jak je udělaný ten cartoon style jako ten obrázek v tom shopu, udělej je takhle i ve hře jako cartoon ale 3D", approved on the previews 2026-11-30, branch claude/cartoon-golems-b1251e)
What changed:
- Every golem (followers, the egg-hatch reveal, the inventory's and the shop's 3D pictures, the shopkeepers)
  is built in the shop stickers' drawn style (GolemBuilder.toon, opts.Toon defaults on): every part but Neon
  is SmoothPlastic with no Reflectance (flat colours in the golem's own colours, no stone / metal / fabric
  textures), plus at most 5 parts (GolemBuilder.ToonParts): a light lid on the head (or helm, or a costume's
  head cap), a white Neon glint high on the head's front where no gear covers it, navy seams under the head
  and under the torso, a white streak on a gold or silver breastplate. Every budget grew by those 5
  (GolemConfig: Egg 47..79, Limited 71..101, Huge 215, plain 25); the costumes keep the room they had.
- The navy outline round the silhouette is a Highlight (outline only, DepthMode Occluded): ONE over the
  followers' folder (GolemController), ONE over the shopkeepers' folder (ShopkeeperController), one per
  golem on the hatch stage (at most 10 at once; it fades with the golem). Roblox draws at most 31 Highlights
  at a time and its outline is a fixed few pixels wide.
- A ViewportFrame draws no Highlight, so the 3D pictures (owner 2026-11-30 "Ano, přidej") get theirs from
  parts (Builders/GolemViewOutline): two copies of the golem, a navy one and a light one round it (a die-cut
  sticker's edge: the navy alone vanished on the inventory's dark wells), each a little bigger, pushed back
  from the picture's camera and grown by the same factor, so only their rims show round the golem. Pop.show
  adds it to every cartoon golem's picture (the inventory's cards and equipped slots, any Pop.model golem),
  EggPanel to its cards (once per cached model), GolemController's turning detail view keeps it beside the
  golem and turns it along (follow). Static pictures are drawn once and kept as textures; the detail view is
  the one live picture (about 3x its golem's parts).
- The classic textured look stays for the golden dragon statue (map unchanged, v86) and for the shop
  stickers' export (export_golem_stickers: PictureModels.build(name, { Toon = false })), so the uploaded
  sticker sheets draw exactly as before. The walk (GolemGait) moves HeadToon* with the head.
- Previews: lune run tools/lune/export_scene.luau golem_cartoon [kinds | all] (golem_classic: the old look),
  SHOTS_EXTRA=tools/preview/golem_cartoon_shots.json / golem_cartoon_all_shots.json node tools/preview/render.mjs ...;
  the preview viewer now draws a scene's Highlights (export: scene.highlights).
What to test in Studio:
1. Equip 3 golems (an egg golem, a Royal knight, a Dragonforge one): flat bright colours, no stone or metal
   texture, a navy outline round each follower, a light top on the head, a white glint on its face, dark
   lines under the head and at the waist. Walk, run, jump, stop: the lid, glint and seams stay on the head
   and body (no part left behind when the head bobs). PC, phone and console.
2. Two players with 3 followers each near each other: every follower outlined; behind a wall the outline
   is hidden (Occluded). Hover an ore chunk: its white pick-up highlight still shows (the item highlight).
3. Open 1, 3 and 10 eggs: every revealed golem outlined; as they fly into the player the outline fades out
   with them, nothing stays on the screen.
4. Golem inventory: every card, the 3 equipped slots and the big turning golem have a navy outline with a
   light edge round it, lined up with the golem (no gap, no offset, also while the big one turns); a Mythic's
   aura disc has none. The egg panel's golem cards the same (black silhouettes for undiscovered golems stay
   black). Scroll the 60-golem inventory on a phone: smooth. The shop's drawn stickers look exactly as before.
5. The shopkeeper golems in town: cartoon look and outlined; the golden dragon statue on the plaza
   unchanged.
6. Phone: no frame drops with 8 players x 3 followers (5 parts more per golem, 3 Highlights in all).
