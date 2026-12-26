<p align="center">
  <img src="docs/img/capa.jpg" alt="Capa de Breath of Embers: o grupo reunido numa clareira da floresta" width="520">
</p>

<p align="center">
  <b>Um remake HD-2D de fã, feito em cima de Breath of Fire IV.</b><br>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/vers%C3%A3o-0.15-e8582a" alt="versão 0.15">
  <img src="https://img.shields.io/badge/estado-em%20desenvolvimento-ffb14e" alt="em desenvolvimento">
  <img src="https://img.shields.io/badge/licen%C3%A7a-GPL--3.0-5b2338" alt="GPL-3.0">
  <img src="https://img.shields.io/badge/n%C3%A3o%20inclui-o%20jogo-23142c" alt="não inclui o jogo">
</p>

<p align="center">
  <a href="#antes-e-depois">Antes e depois</a> ·
  <a href="#por-que-eu-fiz-isto">Por que eu fiz isto</a> ·
  <a href="#o-que-mudou">O que mudou</a> ·
  <a href="#como-está-sendo-feito">Como está sendo feito</a> ·
  <a href="#próximos-passos">Próximos passos</a> ·
  <a href="docs/INSTALAR.md">Instalar</a> ·
  <a href="README.en.md"><b>English</b></a>
</p>

---

## Antes e depois

Mesma cena e mesma câmera. À esquerda da barra, a imagem do PlayStation em 320x240. À direita, o Breath of Embers.

<p align="center"><img src="docs/img/barra-vila.gif" alt="Barra passando sobre a vila: do original para o remake" width="100%"></p>

<table>
  <tr>
    <td width="50%"><img src="docs/img/barra-batalha.gif" alt="Batalha, antes e depois"></td>
    <td width="50%"><img src="docs/img/barra-lago.gif" alt="Lago, antes e depois"></td>
  </tr>
</table>

> **Quer puxar a barra você mesmo?** O GitHub não deixa um README ter partes interativas. Baixe o repositório e abra [`docs/comparador.html`](docs/comparador.html) no navegador: são nove cenas para arrastar.

## Por que eu fiz isto

Breath of Fire IV fez parte da minha infância. Foi nele que me apaixonei por pixel art, e até hoje, para mim, as animações dele estão entre as melhores que já vi.

É uma pena que a franquia tenha sido esquecida. Para matar essa vontade de ver algo novo, decidi embarcar nesta jornada junto com o Claude, e está sendo uma experiência muito boa.

Estou construindo nos meus moldes. Eu só queria fazer, em cima do BoF IV, algo que tivesse a minha cara. Mas nada aqui é definitivo: **tudo é reversível e alterável**. Se você prefere o pixel original, a câmera original ou o jogo sem partícula nenhuma, é só desligar.

Sempre fiz com muito amor e vou continuar me dedicando. Espero que agrade a maior parte de quem também guarda esse jogo na memória.

O nome vem daí: o fogo ficou esquecido, mas a brasa continua acesa.

## O que mudou

### Personagens: pixel art respeitada

Todo sprite do jogo (grupo, moradores, inimigos, chefes) é redesenhado em alta resolução na hora, usando só as cores do desenho original. As animações são as mesmas, quadro a quadro. Você escolhe o estilo:

<p align="center"><img src="docs/img/estilos-de-sprite.png" alt="Os três estilos de sprite lado a lado" width="100%"></p>

| Estilo | Como fica |
|---|---|
| **Pixel perfeito** | o pixel original, quadrado e nítido, sem mexer em nada |
| **Pixel definido** (padrão) | pixel com metade do tamanho, ainda pixelado |
| **Liso** | os degraus dos pixels viram curvas |

Por cima vai o **volume**: luz e sombra em degraus de pixel, que arredondam braços, pernas e roupa sem mudar o desenho. A força é ajustável.

<p align="center"><img src="docs/img/volume.png" alt="Personagem e cavalo antes e depois do volume" width="100%"></p>

### Mundo: luz, ar e água

<p align="center"><img src="docs/img/campo.gif" alt="Caminhando pela vila com luz, partículas e foco de câmera" width="100%"></p>

- **Acabamento HD-2D:** raios de luz, sombra de nuvens passando no chão, foco de câmera, brilho e sombra de contato.
- **Cada lugar tem o seu ar:** folhas na mata, pétalas e borboletas na vila, areia no deserto, brasa no vulcão, neve, gotas na caverna. São 16 ambientes, com formas e movimentos diferentes, não só cores.
- **Clima:** limpo, chuva, neve ou mudando sozinho.
- **Água** com reflexo, ondas e brilho do sol.
- **Hora do dia:** do jeito do mapa, ou amanhecer, dia, entardecer, noite e ciclo completo.
- **Cenários** com textura quatro vezes maior, e vegetação repintada: folhas e lâminas de grama no lugar do borrão verde.

<table>
  <tr>
    <td width="50%"><img src="docs/img/chuva.gif" alt="Chuva caindo na vila"><br><sub><b>Chuva.</b> A luz esfria e as gotas marcam o chão.</sub></td>
    <td width="50%"><img src="docs/img/agua.gif" alt="Lago com reflexo e ondas"><br><sub><b>Água.</b> Ondas, reflexo e névoa sobre o lago.</sub></td>
  </tr>
</table>

### Batalha

<p align="center"><img src="docs/img/batalha.gif" alt="Um turno de batalha com os novos números e efeitos de impacto" width="100%"></p>

- Números de dano novos, que saltam e assentam.
- Faíscas, clarão e tremor curto quando o golpe acerta.
- Sombra macia no lugar da mancha preta.
- Arenas em alta resolução.

### Menus e telas

<p align="center"><img src="docs/img/titulo.jpg" alt="Tela de título: um dragão de folhas sobre um campo, em aquarela" width="100%"></p>

<p align="center"><img src="docs/img/menu.png" alt="Menu do acampamento, antes e depois" width="100%"></p>

- Janelas, letras, ícones e números refeitos em alta resolução, inclusive nas lojas e na batalha.
- Tela de título nova: um dragão de folhas em aquarela, pintado para caber na tela larga.
- Filme de abertura em HD.
- Tela larga (16:9) no campo e na batalha, mostrando mais cenário.
- Modo foto (F9), avanço rápido (F8) e linhas de TV para quem sente falta do tubo.

A lista completa, versão por versão, está em [`MUDANCAS.md`](MUDANCAS.md).

## Como está sendo feito

O ponto de partida é o [bof4-recomp](https://github.com/plaught-armor/bof4-recomp), que transforma o código do jogo de PS1 em um programa nativo de PC. Dele vêm a base técnica, a câmera em terceira pessoa e boa parte das opções de conforto. O Breath of Embers é a camada de cima: a imagem, o ambiente, os efeitos, a interface e as ferramentas de teste.

Eu dirijo: escolho o rumo, jogo, aponto o que está errado e digo o que tem que ficar como era. O [Claude](https://claude.com) escreve o código e testa.

```mermaid
flowchart LR
  A[Eu jogo e aponto] --> B[Claude reproduz a cena]
  B --> C[Muda o código]
  C --> D[Joga sozinho e compara as imagens]
  D -->|ficou estranho| C
  D -->|ficou bom| E[Nova versão]
  E --> A
```

Regras que valem desde o começo:

1. **Fidelidade primeiro.** Se não dá para fazer fiel, não mexe. Os retratos em HD ficaram deformados numa versão e voltaram ao desenho original.
2. **Nada de cara de massinha.** Sprite continua sprite.
3. **Tudo tem botão de desligar.**

### Modo debug

Para testar rápido, o jogo tem um painel próprio (F10): ir para qualquer mapa, começar qualquer batalha ou chefe, ligar e desligar cada efeito, trocar clima e hora do dia.

<p align="center"><img src="docs/img/debug.gif" alt="Percorrendo o menu de debug" width="100%"></p>

O mesmo painel é comandado por roteiros automáticos. É assim que dezenas de mapas e batalhas são percorridos e fotografados antes de cada versão. Todas as cenas do jogo nesta página saíram desse sistema.

## Próximos passos

- [x] Ícones e letras que ainda estavam no pixel antigo
- [x] Vegetação mais bem definida
- [ ] Luz dos personagens vindo do mesmo lado do sol de cada mapa
- [ ] Dragões em 3D com mais detalhe
- [ ] Efeitos de magia em alta resolução

## O que não está aqui

Este repositório **não tem o jogo**, nem imagem de disco, música, filme ou texturas. Também ficam de fora os pacotes de cenário, interface e filme em HD que aparecem nas imagens, porque são feitos em cima da arte da Capcom. Sem eles o código funciona: sprites, luz, clima, água, partículas e efeitos são calculados na hora, a partir do seu próprio disco.

## Créditos

- **Breath of Fire IV** e os personagens que aparecem na capa e nas capturas são da Capcom. Todo o carinho deste projeto é por causa de quem desenhou, animou e compôs aquele jogo.
- **[plaught-armor](https://github.com/plaught-armor)**, autor do [bof4-recomp](https://github.com/plaught-armor/bof4-recomp) e do [ps-recomp](https://github.com/plaught-armor/ps-recomp). Sem esse trabalho, nada disto existiria.
- Código escrito com o [Claude](https://claude.com), da Anthropic.

## Licença e aviso

O código segue a [GPL-3.0](LICENSE), a mesma do projeto de origem.

Projeto de fã, sem fins lucrativos, sem ligação com a Capcom nem aprovação dela. *Breath of Fire* é marca da Capcom. As imagens do jogo aparecem aqui só para mostrar o trabalho feito. É preciso ter a sua própria cópia do jogo.
