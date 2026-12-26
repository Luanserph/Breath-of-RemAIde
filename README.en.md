<p align="center">
  <img src="docs/img/capa.jpg" alt="Breath of Embers cover: the party gathered in a forest glade" width="520">
</p>

<p align="center">
  <b>A fan-made HD-2D remake built on top of Breath of Fire IV.</b><br>
  The art from 2000 is still the star. Everything around it got light, air and depth.
</p>

<p align="center">
  <a href="#before-and-after">Before and after</a> ·
  <a href="#why">Why</a> ·
  <a href="#what-changed">What changed</a> ·
  <a href="#how-it-is-made">How it is made</a> ·
  <a href="docs/INSTALL.md">Install</a> ·
  <a href="README.md"><b>Português</b></a>
</p>

---

## Before and after

Same scene, same camera. Left of the bar: the PlayStation picture at 320x240. Right: Breath of Embers.

<p align="center"><img src="docs/img/barra-vila.gif" alt="A bar sweeping over a village, from the original to the remake" width="100%"></p>

<table>
  <tr>
    <td width="50%"><img src="docs/img/barra-batalha.gif" alt="A battle, before and after"></td>
    <td width="50%"><img src="docs/img/barra-lago.gif" alt="A lake, before and after"></td>
  </tr>
</table>

To drag the bar yourself, download the repository and open [`docs/comparador.html`](docs/comparador.html) in a browser.

## Why

Breath of Fire IV was part of my childhood. It is where I fell in love with pixel art, and to me its animations are still among the best I have seen. The series was left behind, and I wanted to see something new, so I set out on this with Claude. It has been a great experience.

I am building it my own way, but nothing here is final: **every change can be turned off or altered**. I only wanted to make something on top of BoF IV that felt like mine. I have always worked on it with love, and I will keep at it.

The name comes from that: the fire was forgotten, but the ember still glows.

## What changed

- **Sprites** redrawn in high resolution as the game runs, in the original colours, with the original animation. Three styles: pixel perfect, defined pixels (default) and smooth. Light and shade in whole pixel steps give them volume.
- **HD-2D finish:** light shafts, cloud shadows, depth of field, bloom and contact shadows.
- **Sixteen kinds of place**, each with its own particles and motion, plus rain, snow and a time of day.
- **Water** with reflections, waves and glitter.
- **Battles** with new damage numbers, sparks, a flash and a short shake on a hit.
- **Menus, text, icons and opening movie** in high resolution, and a new title screen.
- **Vegetation** repainted: leaves and grass blades instead of a green blur.
- **Widescreen, photo mode, fast forward, scanlines** and a debug menu that also drives the automatic tests.

<p align="center"><img src="docs/img/campo.gif" alt="Walking through a village with light, particles and depth of field" width="100%"></p>

<table>
  <tr>
    <td width="50%"><img src="docs/img/chuva.gif" alt="Rain over a village"></td>
    <td width="50%"><img src="docs/img/agua.gif" alt="A lake with waves and reflections"></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/img/batalha.gif" alt="A turn of battle with the new numbers"></td>
    <td width="50%"><img src="docs/img/debug.gif" alt="Going through the debug menu"></td>
  </tr>
</table>

<p align="center"><img src="docs/img/estilos-de-sprite.png" alt="The three sprite styles side by side" width="100%"></p>

## Playing in English

The text comes from your disc, so an untouched US disc plays in English. What this project adds, the debug menu and its notices, follows your computer's language and can be set in F10 > Game > Language. See [Installing](docs/INSTALL.md).

## How it is made

The base is [bof4-recomp](https://github.com/plaught-armor/bof4-recomp), a static recompilation of the PS1 game into a native PC program. The technical groundwork, the third-person camera and many comfort options come from there. Breath of Embers is the layer on top. I direct, play and point at what is wrong; [Claude](https://claude.com) writes the code and tests it.

## What is not here

**No game data**: no disc image, music, movie or textures. The HD packs for maps, interface and movie seen in the pictures are left out too, because they are built on Capcom's art. You need your own copy of the US PS1 release.

## Licence and notice

Code under the [GPL-3.0](LICENSE), like the project it builds on. This is a non-profit fan project, not affiliated with or endorsed by Capcom. *Breath of Fire* is a trademark of Capcom.
