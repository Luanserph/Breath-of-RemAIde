# Instalar

[English](INSTALL.md)

Hoje só o Windows é usado no dia a dia. O jogo é compilado no seu PC, a partir do seu próprio disco.

## O que você precisa

- Sua cópia de **Breath of Fire IV de PS1, versão americana** (SLUS-01324), em `.bin` de 2352 bytes por setor. O `conferir-disco.bat` diz se serve.
- [Git](https://git-scm.com).
- [Odin dev-2026-10](https://github.com/odin-lang/Odin/releases/tag/dev-2026-10), o zip de Windows, extraído numa pasta chamada `odin` dentro desta.
- [Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/) com "Desenvolvimento para desktop com C++".
- Uns 10 GB de RAM livre para compilar.
- Placa de vídeo com Vulkan 1.3. Sem ela o jogo abre, mas sem o acabamento HD-2D.

## Passo a passo

1. Baixe este repositório e extraia fora de Arquivos de Programas.
2. Arraste o `.bin` do jogo para cima do `instalar.bat`. Ele copia a imagem; o seu arquivo não é alterado.
3. Abra o `jogar.bat`.

Para atualizar, baixe a versão nova por cima e abra o `jogar.bat`. Saves, fotos e ajustes ficam.

## Idioma

O texto do jogo vem do seu disco. Com o disco americano original, o jogo fica em inglês. Com uma imagem que já tenha a tradução de fã em português aplicada, fica em português, desde que o executável seja o americano original.

## Teclas

| Tecla | O que faz |
|---|---|
| F6 | começa uma batalha, andando pelo campo |
| F7 | mostra a placa em uso e as imagens por segundo |
| F8 | avanço rápido |
| F9 | modo foto |
| F10 | modo debug |
| F11 | tela cheia |

## Voltar ao original

Tudo liga e desliga em **F10 > Visual** ou, no menu do acampamento, em **Setting > Extras**. Os mesmos ajustes ficam em `port\bof4.ini`:

```ini
[window]
detail = 1            ; resolução do PS1 (1), dobro (2) ou quádruplo (4)
widescreen = false    ; 4:3
hd2d = false          ; luz, partículas, água e foco
hd_sprites = false    ; sprites originais
hd_maps = false
hd_art = false
hit_effects = false

[camera]
third_person = false  ; câmera original
```

## Cuidado

Depois de usar o modo debug, não salve por cima do seu jogo: a história pode ficar inconsistente.
